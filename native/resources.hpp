#pragma once
#include "gpu.hpp"

inline void Graphics::allocate(Resource &r, VkMemoryRequirements req, bool host) {
    auto wanted = host ? VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT
                       : VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT;
    VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO};
    ai.allocationSize = req.size;
    for (U i = 0; i < memory.memoryTypeCount; i++) {
        if (!(req.memoryTypeBits & (1u << i)) || (memory.memoryTypes[i].propertyFlags & wanted) != wanted)
            continue;
        ai.memoryTypeIndex = i;
        VK(vkAllocateMemory(dev, &ai, nullptr, &r.memory));
        if (host)
            VK(vkMapMemory(dev, r.memory, 0, VK_WHOLE_SIZE, 0, &r.mapped));
        return;
    }
    throw std::runtime_error("No suitable Vulkan memory type");
}
inline Ref Graphics::buffer(U size, U usage, bool mapped) {
    Ref r = hold(std::make_shared<Resource>(dev));
    r->size = size;
    VkBufferCreateInfo bi{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO};
    bi.size = size;
    bi.usage = VK_BUFFER_USAGE_TRANSFER_SRC_BIT | VK_BUFFER_USAGE_TRANSFER_DST_BIT;
    if (usage & 64)
        bi.usage |= VK_BUFFER_USAGE_UNIFORM_BUFFER_BIT;
    if (usage & 128)
        bi.usage |= VK_BUFFER_USAGE_STORAGE_BUFFER_BIT;
    if (usage & 256)
        bi.usage |= VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT;
    VK(vkCreateBuffer(dev, &bi, nullptr, &r->buffer));
    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(dev, r->buffer, &req);
    allocate(*r, req, mapped || (usage & 1));
    VK(vkBindBufferMemory(dev, r->buffer, r->memory, 0));
    if (!r->mapped)
        vkCmdFillBuffer(cmd, r->buffer, 0, VK_WHOLE_SIZE, 0);
    return r;
}
inline Ref Graphics::image(VkFormat fmt, U x, U y, U z, bool volume, U mips, U usage, bool cube) {
    Ref r = hold(std::make_shared<Resource>(dev));
    r->width = x;
    r->height = y;
    r->volume = volume;
    r->layers = volume ? 1 : z;
    r->mips = mips;
    r->format = fmt;
    r->depth = (fmt == VK_FORMAT_D16_UNORM || fmt == VK_FORMAT_D32_SFLOAT);
    VkImageCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
    ci.imageType = volume ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D;
    ci.flags = cube ? VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT : 0;
    ci.format = fmt;
    ci.extent = {x, y, volume ? z : 1};
    ci.mipLevels = mips;
    ci.arrayLayers = r->layers;
    ci.samples = VK_SAMPLE_COUNT_1_BIT;
    ci.usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
    if (usage & 4)
        ci.usage |= VK_IMAGE_USAGE_SAMPLED_BIT;
    if (usage & 8)
        ci.usage |= VK_IMAGE_USAGE_STORAGE_BIT;
    if (usage & 16)
        ci.usage |= r->depth ? VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT : VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    VK(vkCreateImage(dev, &ci, nullptr, &r->image));
    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(dev, r->image, &req);
    allocate(*r, req, false);
    VK(vkBindImageMemory(dev, r->image, r->memory, 0));
    VkImageSubresourceRange range{r->aspect(), 0, mips, 0, r->layers};
    transition(r->image, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_GENERAL, range);
    if (r->depth) {
        VkClearDepthStencilValue clear{};
        vkCmdClearDepthStencilImage(cmd, r->image, VK_IMAGE_LAYOUT_GENERAL, &clear, 1, &range);
    } else {
        VkClearColorValue clear{};
        vkCmdClearColorImage(cmd, r->image, VK_IMAGE_LAYOUT_GENERAL, &clear, 1, &range);
    }
    return r;
}
inline Ref Graphics::view(Ref r, std::string type, U mip, U levels, U layer, U count) {
    Ref v = std::make_shared<Resource>(dev);
    v->keep.push_back(r);
    v->width = std::max(1u, r->width >> mip);
    v->height = std::max(1u, r->height >> mip);
    v->format = r->format;
    VkImageViewCreateInfo ci{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
    ci.image = r->image;
    ci.format = r->format;
    ci.viewType = r->volume                                               ? VK_IMAGE_VIEW_TYPE_3D
                  : type == "cube"                                        ? VK_IMAGE_VIEW_TYPE_CUBE
                  : type == "2d-array" || (type.empty() && r->layers > 1) ? VK_IMAGE_VIEW_TYPE_2D_ARRAY
                                                                          : VK_IMAGE_VIEW_TYPE_2D;
    ci.subresourceRange = {r->aspect(), mip, levels ? levels : r->mips - mip, layer, count ? count : r->layers - layer};
    VK(vkCreateImageView(dev, &ci, nullptr, &v->view));
    return v;
}
inline Ref Graphics::sampler(bool repeat, bool compare, bool mip) {
    Ref ref = std::make_shared<Resource>(dev);
    VkSamplerCreateInfo s{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
    s.magFilter = s.minFilter = VK_FILTER_LINEAR;
    s.mipmapMode = mip ? VK_SAMPLER_MIPMAP_MODE_LINEAR : VK_SAMPLER_MIPMAP_MODE_NEAREST;
    s.addressModeU = s.addressModeV = s.addressModeW =
        repeat ? VK_SAMPLER_ADDRESS_MODE_REPEAT : VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    s.maxLod = VK_LOD_CLAMP_NONE;
    s.compareEnable = compare;
    s.compareOp = VK_COMPARE_OP_LESS;
    VK(vkCreateSampler(dev, &s, nullptr, &ref->sampler));
    return ref;
}
inline void Graphics::copyImage(Ref from, Ref to, U src, U dst, U width, U height, U layers) {
    barrier();
    VkImageCopy copy{};
    copy.srcSubresource = {from->aspect(), 0, src, layers};
    copy.dstSubresource = {to->aspect(), 0, dst, layers};
    copy.extent = {width, height, 1};
    vkCmdCopyImage(cmd, hold(from)->image, VK_IMAGE_LAYOUT_GENERAL, hold(to)->image, VK_IMAGE_LAYOUT_GENERAL, 1, &copy);
}
inline void Graphics::submit(const std::string &capture) {
    Ref pixels;
    if (measure)
        vkCmdWriteTimestamp(cmd, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, queries, 1);
    if (hasFrame) {
        VkImage swap = targets[index].image;
        auto layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
        if (!capture.empty()) {
            if (!captureSupported)
                throw std::runtime_error("Surface cannot be captured");
            pixels = buffer(extent.width * extent.height * 4, 1, false);
            transition(swap, layout, VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL);
            layout = VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL;
            VkBufferImageCopy copy{};
            copy.imageSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
            copy.imageExtent = {extent.width, extent.height, 1};
            vkCmdCopyImageToBuffer(cmd, swap, layout, pixels->buffer, 1, &copy);
        }
        transition(swap, layout, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR);
    }
    VK(vkEndCommandBuffer(cmd));
    VkPipelineStageFlags stage = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    VkSubmitInfo si{VK_STRUCTURE_TYPE_SUBMIT_INFO};
    si.commandBufferCount = 1;
    si.pCommandBuffers = &cmd;
    if (hasFrame) {
        si.waitSemaphoreCount = 1;
        si.pWaitSemaphores = &slot->ready;
        si.pWaitDstStageMask = &stage;
        si.signalSemaphoreCount = 1;
        si.pSignalSemaphores = &targets[index].rendered;
    }
    VK(vkResetFences(dev, 1, &slot->done));
    VK(vkQueueSubmit(queue, 1, &si, slot->done));
    if (hasFrame) {
        VkPresentInfoKHR pi{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
        pi.swapchainCount = 1;
        pi.pSwapchains = &chain;
        pi.pImageIndices = &index;
        pi.waitSemaphoreCount = 1;
        pi.pWaitSemaphores = &targets[index].rendered;
        auto status = vkQueuePresentKHR(queue, &pi);
        if (status == VK_SUBOPTIMAL_KHR || status == VK_ERROR_OUT_OF_DATE_KHR)
            dirty = true;
        else
            VK(status);
    }
    // A previous pair can still be available until this submission executes
    // its query reset. WAIT_BIT alone then returns the previous frame again.
    if (measure || pixels)
        VK(vkWaitForFences(dev, 1, &slot->done, true, UINT64_MAX));
    if (measure) {
        uint64_t result[maxQueries]{};
        VK(vkGetQueryPoolResults(dev, queries, 0, 2 + U(markers.size()), sizeof(result), result, sizeof(uint64_t),
                                 VK_QUERY_RESULT_64_BIT | VK_QUERY_RESULT_WAIT_BIT));
        auto ms = [&](U end, U start) {
            return double((result[end] - result[start]) & (UINT64_MAX >> (64 - validBits))) * timestampPeriod / 1e6;
        };
        elapsed = ms(1, 0);
        // Wide finishes the opaque hits. Include intervening copies and barriers
        // with the next pass. The final shade also includes terrain and sky.
        for (U i = 1; i < markers.size(); ++i)
            std::cout << "pass " << markers[i] << ' ' << ms(i + 2, i + 1) << '\n';
    }
    if (pixels) {
        if (capture == "-") {
            auto output = GetStdHandle(STD_OUTPUT_HANDLE);
            DWORD remaining = DWORD(pixels->size), done = 0;
            auto data = static_cast<const char *>(pixels->mapped);
            while (remaining) {
                if (!WriteFile(output, data, remaining, &done, nullptr) || !done)
                    throw std::runtime_error("Failed sending frame to FFmpeg");
                remaining -= done;
                data += done;
            }
            current ^= 1;
            return;
        }
        BITMAPINFOHEADER header{sizeof(BITMAPINFOHEADER), LONG(extent.width), -LONG(extent.height), 1, 32, BI_RGB};
        constexpr U offset = sizeof(BITMAPFILEHEADER) + sizeof(header);
        BITMAPFILEHEADER file{0x4D42, offset + U(pixels->size), 0, 0, offset};
        std::ofstream out(capture, std::ios::binary);
        out.write((char *)&file, sizeof(file));
        out.write((char *)&header, sizeof(header));
        out.write((char *)pixels->mapped, pixels->size);
        if (!out)
            throw std::runtime_error("Capture failed");
    }
    current ^= 1;
}
