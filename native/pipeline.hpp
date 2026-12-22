#pragma once
#include "gpu.hpp"

inline void Graphics::loadShaders() {
    Bytes b = asset(101);
    while (!b.empty()) {
        if (b.size() < 12)
            throw std::runtime_error("Incomplete stage table");
        auto h = reinterpret_cast<const U *>(b.data());
        U nameLen = h[0], bindings = h[1], size = h[2];
        if (12ull + nameLen + bindings * 8ull + size > b.size() || !nameLen || b[11 + nameLen])
            throw std::runtime_error("Invalid stage");
        std::string label((const char *)(h + 3));
        auto &s = shaders[label];
        s.entry = label.substr(label.find_last_of('.') + 1);
        auto input = h + 3 + nameLen / 4;
        for (U j = 0; j < bindings; j++)
            s.inputs[input[j * 2]] = VkDescriptorType(input[j * 2 + 1]);
        VkShaderModuleCreateInfo desc{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
        desc.codeSize = size;
        desc.pCode = input + bindings * 2;
        VK(vkCreateShaderModule(dev, &desc, nullptr, &s.module));
        b = b.subspan(12 + nameLen + bindings * 8 + size);
    }
}
inline Ref Graphics::pipeline(std::string a, std::string b, VkFormat color, VkFormat depth, bool write, bool strip) {
    if (poll)
        poll();
    Ref r = std::make_shared<Resource>(dev);
    if (breakdown && (a.starts_with("wide.") || a.starts_with("weather-") || a.starts_with("fog-") || a == "shade.main"))
        r->timerName = a.substr(0, a.find('.'));
    bool render = color || depth;
    VkPipelineShaderStageCreateInfo stages[2]{};
    U count = 0;
    auto stage = [&](std::string label, VkShaderStageFlagBits type) {
        if (!shaders.contains(label))
            throw std::runtime_error("Unknown shader " + label);
        auto &src = shaders.at(label);
        auto &s = stages[count++];
        s.sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
        s.module = src.module;
        s.pName = src.entry.c_str();
        s.stage = type;
        r->bindings.insert(src.inputs.begin(), src.inputs.end());
    };
    stage(a, render ? VK_SHADER_STAGE_VERTEX_BIT : VK_SHADER_STAGE_COMPUTE_BIT);
    if (!b.empty())
        stage(b, VK_SHADER_STAGE_FRAGMENT_BIT);
    std::vector<VkDescriptorSetLayoutBinding> list;
    for (auto [id, type] : r->bindings)
        list.push_back(
            {id, type, 1,
             render ? VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT : U(VK_SHADER_STAGE_COMPUTE_BIT),
             nullptr});
    VkDescriptorSetLayoutCreateInfo li{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
    li.bindingCount = U(list.size());
    li.pBindings = list.data();
    VK(vkCreateDescriptorSetLayout(dev, &li, nullptr, &r->setLayout));
    VkPipelineLayoutCreateInfo pi{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
    pi.setLayoutCount = 1;
    pi.pSetLayouts = &r->setLayout;
    VK(vkCreatePipelineLayout(dev, &pi, nullptr, &r->layout));
    if (!render) {
        VkComputePipelineCreateInfo ci{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
        ci.stage = stages[0];
        ci.layout = r->layout;
        check(vkCreateComputePipelines(dev, VK_NULL_HANDLE, 1, &ci, nullptr, &r->pipe), a.c_str());
        return r;
    }
    VkPipelineRenderingCreateInfo next{VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO};
    next.colorAttachmentCount = color ? 1 : 0;
    next.pColorAttachmentFormats = &color;
    next.depthAttachmentFormat = depth;
    VkPipelineVertexInputStateCreateInfo vi{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
    VkPipelineInputAssemblyStateCreateInfo ia{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
    ia.topology = strip ? VK_PRIMITIVE_TOPOLOGY_TRIANGLE_STRIP : VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
    VkPipelineViewportStateCreateInfo vp{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
    vp.viewportCount = vp.scissorCount = 1;
    VkPipelineRasterizationStateCreateInfo raster{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
    raster.lineWidth = 1;
    raster.frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE;
    VkPipelineMultisampleStateCreateInfo ms{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
    ms.rasterizationSamples = VK_SAMPLE_COUNT_1_BIT;
    VkPipelineDepthStencilStateCreateInfo ds{VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
    ds.depthTestEnable = !!depth;
    ds.depthWriteEnable = write;
    ds.depthCompareOp = depth == VK_FORMAT_D32_SFLOAT && write ? VK_COMPARE_OP_GREATER : VK_COMPARE_OP_ALWAYS;
    VkPipelineColorBlendAttachmentState at{};
    at.colorWriteMask = 15;
    VkPipelineColorBlendStateCreateInfo blend{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
    blend.attachmentCount = next.colorAttachmentCount;
    blend.pAttachments = &at;
    VkDynamicState states[]{VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR};
    VkPipelineDynamicStateCreateInfo dynamic{VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};
    dynamic.dynamicStateCount = 2;
    dynamic.pDynamicStates = states;
    VkGraphicsPipelineCreateInfo ci{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, &next};
    ci.stageCount = count;
    ci.pStages = stages;
    ci.pVertexInputState = &vi;
    ci.pInputAssemblyState = &ia;
    ci.pViewportState = &vp;
    ci.pRasterizationState = &raster;
    ci.pMultisampleState = &ms;
    ci.pDepthStencilState = &ds;
    ci.pColorBlendState = &blend;
    ci.pDynamicState = &dynamic;
    ci.layout = r->layout;
    check(vkCreateGraphicsPipelines(dev, VK_NULL_HANDLE, 1, &ci, nullptr, &r->pipe), a.c_str());
    return r;
}
inline Ref Graphics::group(Ref pipe, const std::map<U, Ref> &resources) {
    Ref g = std::make_shared<Resource>(dev);
    g->pool = pool;
    g->keep.push_back(pipe);
    VkDescriptorSetAllocateInfo ai{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO};
    ai.descriptorPool = pool;
    ai.descriptorSetCount = 1;
    ai.pSetLayouts = &pipe->setLayout;
    VK(vkAllocateDescriptorSets(dev, &ai, &g->set));
    std::vector<VkDescriptorImageInfo> imgs(pipe->bindings.size());
    std::vector<VkDescriptorBufferInfo> bufs(imgs.size());
    std::vector<VkWriteDescriptorSet> writes(imgs.size());
    U i = 0;
    for (auto [binding, type] : pipe->bindings) {
        if (!resources.contains(binding))
            throw std::runtime_error("Missing binding " + std::to_string(binding));
        auto &item = resources.at(binding);
        g->keep.push_back(item);
        auto &w = writes[i];
        w.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
        w.dstSet = g->set;
        w.dstBinding = binding;
        w.descriptorType = type;
        w.descriptorCount = 1;
        if (type == VK_DESCRIPTOR_TYPE_STORAGE_BUFFER || type == VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER) {
            if (!item->buffer)
                throw std::runtime_error("A Vulkan buffer was expected");
            bufs[i] = {item->buffer, 0, item->size};
            w.pBufferInfo = &bufs[i];
        } else {
            if (type == VK_DESCRIPTOR_TYPE_SAMPLER ? !item->sampler : !item->view)
                throw std::runtime_error("Invalid sampler or image view");
            imgs[i] = {item->sampler, item->view, VK_IMAGE_LAYOUT_GENERAL};
            w.pImageInfo = &imgs[i];
        }
        i++;
    }
    vkUpdateDescriptorSets(dev, i, writes.data(), 0, nullptr);
    return g;
}
inline void Graphics::dispatch(Ref p, Ref g, U x, U y, U z, Ref indirect) {
    barrier();
    vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, hold(p)->pipe);
    vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_COMPUTE, p->layout, 0, 1, &hold(g)->set, 0, nullptr);
    if (indirect)
        vkCmdDispatchIndirect(cmd, hold(indirect)->buffer, x);
    else
        vkCmdDispatch(cmd, x, y, z);
    mark(p);
}
inline void Graphics::draw(Ref p, Ref g, Ref color, Ref depth, bool readonly, U n, U instances, U first, U base,
                           Ref indirect) {
    barrier();
    VkRenderingAttachmentInfo at{VK_STRUCTURE_TYPE_RENDERING_ATTACHMENT_INFO};
    auto target = color ? color : depth;
    auto size = target ? VkExtent2D{target->width, target->height} : extent;
    at.imageView = target ? hold(target)->view : targets[index].view;
    at.imageLayout = target ? VK_IMAGE_LAYOUT_GENERAL : VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;
    at.loadOp = readonly ? VK_ATTACHMENT_LOAD_OP_LOAD : VK_ATTACHMENT_LOAD_OP_CLEAR;
    at.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
    VkRenderingInfo ri{VK_STRUCTURE_TYPE_RENDERING_INFO};
    ri.renderArea.extent = size;
    ri.layerCount = 1;
    if (depth)
        ri.pDepthAttachment = &at;
    else {
        ri.colorAttachmentCount = 1;
        ri.pColorAttachments = &at;
    }
    vkCmdBeginRendering(cmd, &ri);
    VkViewport vp{0, 0, float(size.width), float(size.height), 0, 1};
    vkCmdSetViewport(cmd, 0, 1, &vp);
    vkCmdSetScissor(cmd, 0, 1, &ri.renderArea);
    vkCmdBindPipeline(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, hold(p)->pipe);
    vkCmdBindDescriptorSets(cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, p->layout, 0, 1, &hold(g)->set, 0, nullptr);
    if (indirect)
        vkCmdDrawIndirect(cmd, hold(indirect)->buffer, n, 1, sizeof(VkDrawIndirectCommand));
    else
        vkCmdDraw(cmd, n, instances, first, base);
    vkCmdEndRendering(cmd);
    mark(p);
}
