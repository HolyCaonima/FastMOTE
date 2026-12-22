#pragma once
#include "resources.hpp"
#include "terrain.hpp"
#include "pipeline.hpp"
#include <quickjs.h>

// Local scripting for the shared terrain, camera and render graph. No JS engine
// handles escape to the Vulkan device. A submitted frame owns its resources
// until its fence signals, even if the graph drops an old view mid-frame.
static JSClassID handleClass;
static std::string stringOf(JSContext *c, JSValueConst value) {
    const char *p = JS_ToCString(c, value);
    if (!p)
        return {};
    std::string s = p;
    JS_FreeCString(c, p);
    return s;
}
static VkFormat formatOf(const std::string &s) {
    static const std::map<std::string, VkFormat> known{{"", VK_FORMAT_UNDEFINED},
                                                       {"bgra8unorm", VK_FORMAT_B8G8R8A8_UNORM},
                                                       {"rgba8unorm", VK_FORMAT_R8G8B8A8_UNORM},
                                                       {"rgba16float", VK_FORMAT_R16G16B16A16_SFLOAT},
                                                       {"r16float", VK_FORMAT_R16_SFLOAT},
                                                       {"rg8unorm", VK_FORMAT_R8G8_UNORM},
                                                       {"rg16float", VK_FORMAT_R16G16_SFLOAT},
                                                       {"rg32float", VK_FORMAT_R32G32_SFLOAT},
                                                       {"rg32uint", VK_FORMAT_R32G32_UINT},
                                                       {"depth16unorm", VK_FORMAT_D16_UNORM},
                                                       {"depth32float", VK_FORMAT_D32_SFLOAT}};
    if (!known.contains(s))
        throw std::runtime_error("Unknown texture format " + s);
    return known.at(s);
}
static JSValue nativeCall(JSContext *c, JSValueConst, int argc, JSValueConst *argv) {
    auto &g = *static_cast<Graphics *>(JS_GetContextOpaque(c));
    auto arg = [&](int i) {
        if (i >= argc)
            throw std::runtime_error("Missing argument");
        return argv[i];
    };
    auto number = [&](int i) {
        U n = 0;
        if (JS_ToUint32(c, &n, arg(i)))
            throw std::runtime_error("Bad integer");
        return n;
    };
    auto str = [&](int i) { return stringOf(c, arg(i)); };
    auto obj = [&](int i) -> Ref {
        auto ref = static_cast<Ref *>(JS_GetOpaque(arg(i), handleClass));
        if (!ref)
            throw std::runtime_error("Invalid Vulkan handle at " + std::to_string(i));
        return *ref;
    };
    auto optional = [&](int i) -> Ref { return JS_IsObject(arg(i)) ? obj(i) : nullptr; };
    auto wrap = [&](Ref ref) {
        auto v = JS_NewObjectClass(c, handleClass);
        JS_SetOpaque(v, new Ref(std::move(ref)));
        return v;
    };
    std::string op;
    try {
        op = str(0);
        if (op == "now")
            return JS_NewFloat64(
                c,
                std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now().time_since_epoch()).count());
        if (op == "log")
            std::cout << str(1) << std::endl;
        else if (op == "flush") {
            if (g.hasFrame)
                throw std::runtime_error("Cannot flush a live frame");
            g.submit();
            VK(vkQueueWaitIdle(g.queue));
            g.begin(false);
        } else if (op == "terrain") {
            const bool change = !JS_IsNull(arg(2));
            size_t bytes = 0;
            auto orders = change ? JS_GetArrayBuffer(c, &bytes, arg(2)) : nullptr;
            if (bytes % 8 || (bytes && !orders)) throw std::runtime_error("Invalid terrain jobs");
            auto tags = terrain::pump(g, obj(1), reinterpret_cast<const U *>(orders), bytes/8, change);
            return JS_NewArrayBufferCopy(c, reinterpret_cast<const uint8_t *>(tags.data()), tags.size()*4);
        } else if (op == "earth") {
            // The executable owns the same packaged grids as the page. The
            // command buffer holds the staging copy until its fence signals.
            auto data = asset(106);
            auto dem = g.hold(obj(1)), climate = g.hold(obj(2));
            if (dem->format != VK_FORMAT_R16_SFLOAT || climate->format != VK_FORMAT_R16G16B16A16_SFLOAT ||
                dem->width != 3600 || dem->height != 1802 || climate->width != 144 || climate->height != 146 ||
                data.size() != 3600 * 1802 * 2 + 144 * 146 * 8)
                throw std::runtime_error("Invalid Earth grids");
            auto staging = g.buffer(U(data.size()), 4, true);
            std::memcpy(staging->mapped, data.data(), data.size());
            g.barrier();
            VkBufferImageCopy region{};
            region.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
            for (auto &image : {dem, climate}) {
                region.imageExtent = {image->width, image->height, 1};
                vkCmdCopyBufferToImage(g.cmd, staging->buffer, image->image, VK_IMAGE_LAYOUT_GENERAL, 1, &region);
                region.bufferOffset = 3600 * 1802 * 2;
            }
            g.barrier();
        } else if (op == "copyPixels") {
            auto src = g.hold(obj(1)), dst = g.hold(obj(2));
            if (src->format != VK_FORMAT_R16G16B16A16_SFLOAT || number(5) != number(3) * 8)
                throw std::runtime_error("Expected tight RGBA16F");
            g.barrier();
            VkBufferImageCopy region{};
            region.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
            region.imageExtent = {number(3), number(4), 1};
            vkCmdCopyImageToBuffer(g.cmd, src->image, VK_IMAGE_LAYOUT_GENERAL, dst->buffer, 1, &region);
        } else if (op == "buffer")
            return wrap(g.buffer(number(1), number(2), number(3)));
        else if (op == "image")
            return wrap(
                g.image(formatOf(str(1)), number(2), number(3), number(4), number(5), number(6), number(7), number(8)));
        else if (op == "view")
            return wrap(g.view(obj(1), str(2), number(3), number(4), number(5), number(6)));
        else if (op == "sampler")
            return wrap(g.sampler(number(1), number(2), number(3)));
        else if (op == "pipeline")
            return wrap(g.pipeline(str(1), str(2), formatOf(str(3)), formatOf(str(4)), number(5), number(6)));
        else if (op == "group") {
            std::map<U, Ref> resources;
            for (int j = 2; j < argc; j += 2)
                resources.emplace(number(j), obj(j + 1));
            return wrap(g.group(obj(1), resources));
        } else if (op == "dispatch")
            g.dispatch(obj(1), obj(2), number(3), number(4), number(5), optional(6));
        else if (op == "draw")
            g.draw(obj(1), obj(2), optional(3), optional(4), number(5), number(6), number(7), number(8), number(9),
                   optional(10));
        else if (op == "copyImage")
            g.copyImage(obj(1), obj(2), number(3), number(4), number(5), number(6), number(7));
        else if (op == "clear") {
            g.barrier();
            vkCmdFillBuffer(g.cmd, g.hold(obj(1))->buffer, number(2), number(3), 0);
        } else if (op == "copy") {
            g.barrier();
            VkBufferCopy region{number(2), number(4), number(5)};
            vkCmdCopyBuffer(g.cmd, g.hold(obj(1))->buffer, g.hold(obj(3))->buffer, 1, &region);
        } else if (op == "write") {
            auto dst = g.hold(obj(1));
            size_t bytes = 0;
            auto data = JS_GetArrayBuffer(c, &bytes, arg(3));
            size_t start = number(4), len = number(5), offset = number(2);
            if (!data || start + len > bytes || offset + len > dst->size || len % 4)
                throw std::runtime_error("Bad buffer upload");
            if (dst->mapped)
                std::memcpy((char *)dst->mapped + offset, data + start, len);
            else {
                g.barrier();
                while (len) {
                    auto chunk = std::min<size_t>(65536, len);
                    vkCmdUpdateBuffer(g.cmd, dst->buffer, offset, chunk, data + start);
                    len -= chunk;
                    start += chunk;
                    offset += chunk;
                }
            }
        } else if (op == "read") {
            auto src = obj(1);
            if (!src->mapped)
                throw std::runtime_error("Buffer is not host visible");
            if (number(2) + uint64_t(number(3)) > src->size)
                throw std::runtime_error("Read beyond buffer");
            return JS_NewArrayBufferCopy(c, (const uint8_t *)src->mapped + number(2), number(3));
        } else
            throw std::runtime_error("Unknown command");
        return JS_UNDEFINED;
    } catch (const std::exception &e) {
        return JS_ThrowInternalError(c, "%s: %s", op.c_str(), e.what());
    }
}

struct Script {
    Graphics &gpu;
    JSRuntime *rt = JS_NewRuntime();
    JSContext *ctx = JS_NewContext(rt);
    JSValue global = JS_GetGlobalObject(ctx);
    Script(Graphics &g) : gpu(g) {
        JS_SetMaxStackSize(rt, 4 * 1024 * 1024);
        JS_SetContextOpaque(ctx, &gpu);
        JS_NewClassID(rt, &handleClass);
        JSClassDef cls{};
        cls.class_name = "VulkanHandle";
        cls.finalizer = [](JSRuntime *, JSValue v) { delete static_cast<Ref *>(JS_GetOpaque(v, handleClass)); };
        JS_NewClass(rt, handleClass, &cls);
        JS_SetPropertyStr(ctx, global, "vk", JS_NewCFunction(ctx, nativeCall, "vk", 1));
    }
    ~Script() {
        vkDeviceWaitIdle(gpu.dev);
        JS_FreeValue(ctx, global);
        JS_FreeContext(ctx);
        JS_FreeRuntime(rt);
    }
    [[noreturn]] void exception() {
        JSValue err = JS_GetException(ctx);
        std::string msg = stringOf(ctx, err);
        JSValue trace = JS_GetPropertyStr(ctx, err, "stack");
        msg += "\n" + stringOf(ctx, trace);
        JS_FreeValue(ctx, trace);
        JS_FreeValue(ctx, err);
        throw std::runtime_error(msg);
    }
    void jobs() {
        JSContext *c{};
        int status;
        while ((status = JS_ExecutePendingJob(rt, &c)) > 0) {
        }
        if (status < 0)
            exception();
    }
    void init(std::string quality, bool verify) {
        JS_SetPropertyStr(ctx, global, "verifyOnly", JS_NewBool(ctx, verify));
        auto src = asset(102);
        JS_SetPropertyStr(ctx, global, "profile", JS_NewString(ctx, quality.c_str()));
        std::string js((const char *)src.data(), src.size());
        auto result = JS_Eval(ctx, js.c_str(), js.size(), "planet.js", JS_EVAL_TYPE_GLOBAL);
        if (JS_IsException(result))
            exception();
        JS_FreeValue(ctx, result);
        jobs();
        auto ready = JS_GetPropertyStr(ctx, global, "started");
        std::string s = stringOf(ctx, ready);
        JS_FreeValue(ctx, ready);
        if (s != "ok")
            throw std::runtime_error("Renderer startup: " + s);
    }
    std::string frame(double dt, const std::string &event, U held, int dx, int dy, int wheel) {
        JSValue args[]{JS_NewUint32(ctx, gpu.current),
                       JS_NewUint32(ctx, gpu.extent.width),
                       JS_NewUint32(ctx, gpu.extent.height),
                       JS_NewFloat64(ctx, dt),
                       JS_NewString(ctx, event.c_str()),
                       JS_NewUint32(ctx, held),
                       JS_NewInt32(ctx, dx),
                       JS_NewInt32(ctx, dy),
                       JS_NewInt32(ctx, wheel)};
        auto fn = JS_GetPropertyStr(ctx, global, "frame");
        JSValue r = JS_Call(ctx, fn, global, std::size(args), args);
        JS_FreeValue(ctx, fn);
        for (auto arg : args)
            JS_FreeValue(ctx, arg);
        if (JS_IsException(r))
            exception();
        std::string result = stringOf(ctx, r);
        JS_FreeValue(ctx, r);
        jobs();
        return result;
    }
};
