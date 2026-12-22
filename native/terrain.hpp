#pragma once
#include "resources.hpp"
#include <condition_variable>
#include <deque>
#include <filesystem>
#include <mutex>
#include <thread>

// The loader owns its files and CPU memory. Only the render thread records
// copies. Each staging buffer lives until its frame's fence has signalled.
namespace terrain {
constexpr U edge = 244, pixels = edge * edge, count = 70329, slots = 564, batch = 16;
constexpr U ocean = 0x40000000, failed = 0x80000000;
struct Entry { U offset, size, check; };
struct Job { U tile, slot; };
struct Page {
    Job job;
    U status = 0;
    std::vector<uint16_t> data;
};

inline bool decode(std::span<const uint8_t> bytes, U check, std::vector<uint16_t> &out) {
    if (bytes.size() < pixels || bytes.size() > 3 * pixels) return false;
    uint64_t a = 1, b = 0;
    for (auto c : bytes) { a += c; b += a; }
    if (U((b % 65521) << 16 | (a % 65521)) != check) return false;
    out.resize(pixels);
    uint16_t h = 0;
    size_t p = pixels;
    for (U i = 0; i < pixels; ++i) {
        if (bytes[i] == 128) {
            if (p + 2 > bytes.size()) return false;
            h = uint16_t(bytes[p] | U(bytes[p+1]) << 8);
            p += 2;
        } else {
            h += int8_t(bytes[i]);
        }
        out[i] = h;
    }
    return p == bytes.size();
}

class Files {
    std::filesystem::path folder;
    std::vector<Entry> index;
    std::ifstream shard;
    U opened = ~0u;
    std::vector<uint8_t> bytes;

    bool open(const std::filesystem::path &path) {
        std::ifstream f(path / "index.bin", std::ios::binary);
        std::array<U,4> head{};
        if (!f.read(reinterpret_cast<char *>(head.data()), sizeof head) ||
            head != std::array<U,4>{0x32545646, count, edge, 512}) return false;
        std::vector<Entry> data(count);
        if (!f.read(reinterpret_cast<char *>(data.data()), count*sizeof(Entry))) return false;
        folder = path;
        index.swap(data);
        return true;
    }
public:
    void locate() {
        std::vector<wchar_t> path(32768);
        auto n = GetEnvironmentVariableW(L"FASTMOTE_TERRAIN_DIR", path.data(), DWORD(path.size()));
        if (n && n < path.size()) { open(path.data()); return; }
        n = GetModuleFileNameW(nullptr, path.data(), DWORD(path.size()));
        if (!n || n >= path.size()) return;
        auto dir = std::filesystem::path(path.data()).parent_path();
        // Packaged viewer, developer build and out-of-tree checks.
        for (int i=0; i<5; ++i) {
            if (open(dir / "terrain") || open(dir / "public" / "terrain")) return;
            dir = dir.parent_path();
        }
    }
    U read(Page &p) {
        const U id = p.job.tile;
        if (id >= index.size()) return failed;
        const Entry e = index[id];
        if (!e.size) return id < 69120 && !e.offset && !e.check ? ocean : failed;
        if (e.size < pixels || e.size > 3*pixels) return failed;
        if (opened != id / 512) {
            opened = id / 512;
            shard = std::ifstream(folder / ("dem-" + std::to_string(opened) + ".bin"), std::ios::binary);
        }
        bytes.resize(e.size);
        shard.clear();
        if (!shard.seekg(e.offset) || !shard.read(reinterpret_cast<char *>(bytes.data()), e.size))
            return failed;
        return decode(bytes, e.check, p.data) ? 0 : failed;
    }
};

class Reader {
    std::mutex lock;
    std::condition_variable signal;
    std::deque<Job> queue;
    std::deque<Page> ready;
    std::array<U,slots> wanted{};
    bool done = false;
    std::thread worker;

    void run() {
        Files files;
        try { files.locate(); } catch (const std::exception &) {}
        std::unique_lock guard(lock);
        while (true) {
            signal.wait(guard, [&]{ return done || (!queue.empty() && ready.size() < 2*batch); });
            if (done) return;
            Page page{queue.front()};
            queue.pop_front();
            if (wanted[page.job.slot] != page.job.tile + 1) continue;
            guard.unlock();
            try { page.status = files.read(page); }
            catch (const std::exception &) { page.status = failed; }
            guard.lock();
            // A camera cut during the read may already have reassigned the slot.
            if (wanted[page.job.slot] == page.job.tile + 1) {
                wanted[page.job.slot] = 0;
                ready.push_back(std::move(page));
            }
        }
    }
public:
    Reader() : worker([this]{ run(); }) {}
    ~Reader() {
        { std::lock_guard guard(lock); done = true; }
        signal.notify_one();
        worker.join();
    }
    std::vector<Page> take(const U *orders, size_t pairs, bool change) {
        std::vector<Page> pages;
        {
            std::lock_guard guard(lock);
            if (change) {
                wanted.fill(0);
                queue.clear();
                for (size_t i = 0; i < pairs; ++i) {
                    Job j{orders[2*i], orders[2*i+1]};
                    if (j.slot >= slots || j.tile >= count || wanted[j.slot])
                        throw std::runtime_error("Bad terrain request");
                    wanted[j.slot] = j.tile + 1;
                    queue.push_back(j);
                }
                std::erase_if(ready, [&](const Page &p) {
                    auto &tag = wanted[p.job.slot];
                    if (tag != p.job.tile + 1) return true;
                    tag = 0;
                    return false;
                });
            }
            while (!ready.empty() && pages.size() < batch) {
                pages.push_back(std::move(ready.front()));
                ready.pop_front();
            }
        }
        signal.notify_one();
        return pages;
    }
};

inline std::vector<U> pump(Graphics &g, const Ref &image, const U *orders, size_t pairs, bool change) {
    if (image->width != 4*edge || image->height != 4*edge || image->layers != 36 ||
        image->format != VK_FORMAT_R8G8_UNORM || pairs > slots) throw std::runtime_error("Bad terrain cache");
    static Reader reader;
    auto pages = reader.take(orders, pairs, change);
    std::vector<U> tags;
    std::vector<VkBufferImageCopy> regions;
    for (auto &p : pages) {
        U slot = p.job.slot;
        tags.push_back(slot);
        tags.push_back((p.job.tile+1) | p.status);
        if (p.status) continue;
        VkBufferImageCopy region{};
        region.bufferOffset = regions.size() * pixels*2;
        region.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, slot/16, 1};
        region.imageOffset = {int(slot%4*edge), int(slot/4%4*edge), 0};
        region.imageExtent = {edge, edge, 1};
        regions.push_back(region);
    }
    if (!regions.empty()) {
        auto stage = g.buffer(U(regions.size()) * pixels*2, 4, true);
        auto dest = static_cast<uint16_t *>(stage->mapped);
        for (auto &p : pages) if (!p.status) {
            std::memcpy(dest, p.data.data(), pixels*2);
            dest += pixels;
        }
        g.barrier();
        vkCmdCopyBufferToImage(g.cmd, stage->buffer, g.hold(image)->image,
                               VK_IMAGE_LAYOUT_GENERAL, U(regions.size()), regions.data());
        g.barrier();
    }
    return tags;
}
} // namespace terrain
