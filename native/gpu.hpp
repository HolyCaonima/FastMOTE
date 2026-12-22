#pragma once
#include <windows.h>
#include <vulkan/vulkan.h>
#include <algorithm>
#include <array>
#include <functional>
#include <chrono>
#include <memory>
#include <string>
#include <vector>
#include <map>
#include <sstream>
#include <stdexcept>
#include <fstream>
#include <iostream>
#include <span>

using U = uint32_t;
using Bytes = std::span<const uint8_t>;
using namespace std::string_literals;
static Bytes asset(int id) {
    auto r = FindResource(nullptr, MAKEINTRESOURCE(id), RT_RCDATA);
    if (!r)
        throw std::runtime_error("Missing executable resource");
    return {(const uint8_t *)LockResource(LoadResource(nullptr, r)), SizeofResource(nullptr, r)};
}
static void check(VkResult r, const char *op) {
    if (r != VK_SUCCESS)
        throw std::runtime_error(std::string(op) + " failed (" + std::to_string(r) + ")");
}
#define VK(call) check((call), #call)

struct Resource;
using Ref = std::shared_ptr<Resource>;
struct Resource {
    VkDevice dev;
    VkBuffer buffer{};
    VkDeviceMemory memory{};
    VkDeviceSize size{};
    void *mapped{};
    VkImage image{};
    VkImageView view{};
    VkFormat format{};
    U width{}, height{}, layers{1}, mips{1};
    bool volume{}, depth{};
    VkSampler sampler{};
    VkPipeline pipe{};
    std::string timerName;
    VkPipelineLayout layout{};
    VkDescriptorSetLayout setLayout{};
    std::map<U, VkDescriptorType> bindings;
    VkDescriptorPool pool{};
    VkDescriptorSet set{};
    std::vector<Ref> keep;
    explicit Resource(VkDevice d) : dev(d) {}
    ~Resource() {
        if (set)
            vkFreeDescriptorSets(dev, pool, 1, &set);
        if (pipe)
            vkDestroyPipeline(dev, pipe, nullptr);
        if (layout)
            vkDestroyPipelineLayout(dev, layout, nullptr);
        if (setLayout)
            vkDestroyDescriptorSetLayout(dev, setLayout, nullptr);
        if (sampler)
            vkDestroySampler(dev, sampler, nullptr);
        if (view)
            vkDestroyImageView(dev, view, nullptr);
        if (image)
            vkDestroyImage(dev, image, nullptr);
        if (buffer)
            vkDestroyBuffer(dev, buffer, nullptr);
        if (mapped)
            vkUnmapMemory(dev, memory);
        if (memory)
            vkFreeMemory(dev, memory, nullptr);
    }
    VkImageAspectFlags aspect() const { return depth ? VK_IMAGE_ASPECT_DEPTH_BIT : VK_IMAGE_ASPECT_COLOR_BIT; }
};
struct Shader {
    std::map<U, VkDescriptorType> inputs;
    VkShaderModule module{};
    std::string entry;
};
struct FrameSlot {
    VkCommandPool pool{};
    VkCommandBuffer cmd{};
    VkFence done{};
    VkSemaphore ready{};
    std::vector<Ref> keep;
};
struct Target {
    VkImage image{};
    VkImageView view{};
    VkSemaphore rendered{};
};
struct Graphics {
    VkInstance instance{};
    VkSurfaceKHR surface{};
    VkPhysicalDevice card{};
    VkPhysicalDeviceMemoryProperties memory{};
    VkDevice dev{};
    VkQueue queue{};
    U family{};
    std::string name;
    VkDescriptorPool pool{};
    VkQueryPool queries{};
    float timestampPeriod{};
    U validBits{};
    double elapsed{};
    bool measure = false;
    static constexpr U maxQueries = 64;
    bool breakdown = false;
    std::vector<std::string> markers;
    void mark(const Ref &p) {
        if (!measure || p->timerName.empty())
            return;
        if (markers.size() + 2 >= maxQueries)
            throw std::runtime_error("Too many weather timestamps");
        markers.push_back(p->timerName);
        vkCmdWriteTimestamp(cmd, VK_PIPELINE_STAGE_BOTTOM_OF_PIPE_BIT, queries, 1 + U(markers.size()));
    }
    void enableTimer(bool passes) {
        breakdown = passes;
        if (!validBits)
            throw std::runtime_error("The Vulkan queue lacks timestamps");
        VkQueryPoolCreateInfo qi{VK_STRUCTURE_TYPE_QUERY_POOL_CREATE_INFO};
        qi.queryType = VK_QUERY_TYPE_TIMESTAMP;
        qi.queryCount = maxQueries;
        VK(vkCreateQueryPool(dev, &qi, nullptr, &queries));
    }
    VkSwapchainKHR chain{};
    VkFormat output{VK_FORMAT_B8G8R8A8_UNORM};
    VkExtent2D extent{};
    std::map<std::string, Shader> shaders;
    FrameSlot slots[2]{};
    FrameSlot *slot{};
    std::vector<Target> targets;
    U index{}, current{};
    VkCommandBuffer cmd{};
    bool dirty = true, hasFrame = false;
    std::function<void()> poll;
    bool captureSupported = false;
    VkDebugUtilsMessengerEXT debug{};
    U validationErrors = 0;

    static VKAPI_ATTR VkBool32 VKAPI_CALL errors(VkDebugUtilsMessageSeverityFlagBitsEXT,
                                                 VkDebugUtilsMessageTypeFlagsEXT,
                                                 const VkDebugUtilsMessengerCallbackDataEXT *data, void *user) {
        auto &count = static_cast<Graphics *>(user)->validationErrors;
        if (++count <= 12)
            std::cerr << "Validation: " << data->pMessage << std::endl;
        return VK_FALSE;
    }
    void open(HWND hwnd, bool validation) {
        const char *ext[]{VK_KHR_SURFACE_EXTENSION_NAME, VK_KHR_WIN32_SURFACE_EXTENSION_NAME,
                          VK_EXT_DEBUG_UTILS_EXTENSION_NAME};
        const char *layer = "VK_LAYER_KHRONOS_validation";
        VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO};
        app.pApplicationName = "FastMOTE";
        app.apiVersion = VK_API_VERSION_1_3;
        VkInstanceCreateInfo desc{VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO};
        desc.pApplicationInfo = &app;
        desc.ppEnabledExtensionNames = ext;
        desc.enabledExtensionCount = validation ? 3 : 2;
        if (validation) {
            desc.enabledLayerCount = 1;
            desc.ppEnabledLayerNames = &layer;
        }
        VK(vkCreateInstance(&desc, nullptr, &instance));
        if (validation) {
            VkDebugUtilsMessengerCreateInfoEXT log{VK_STRUCTURE_TYPE_DEBUG_UTILS_MESSENGER_CREATE_INFO_EXT};
            log.messageSeverity = VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT;
            log.messageType =
                VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT | VK_DEBUG_UTILS_MESSAGE_TYPE_GENERAL_BIT_EXT;
            log.pfnUserCallback = errors;
            log.pUserData = this;
            auto make =
                (PFN_vkCreateDebugUtilsMessengerEXT)vkGetInstanceProcAddr(instance, "vkCreateDebugUtilsMessengerEXT");
            VK(make(instance, &log, nullptr, &debug));
        }
        VkWin32SurfaceCreateInfoKHR ws{VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR};
        ws.hinstance = GetModuleHandle(nullptr);
        ws.hwnd = hwnd;
        VK(vkCreateWin32SurfaceKHR(instance, &ws, nullptr, &surface));
        U n = 0;
        VK(vkEnumeratePhysicalDevices(instance, &n, nullptr));
        std::vector<VkPhysicalDevice> cards(n);
        VK(vkEnumeratePhysicalDevices(instance, &n, cards.data()));
        int best = -1;
        for (auto candidate : cards) {
            VkPhysicalDeviceProperties p;
            vkGetPhysicalDeviceProperties(candidate, &p);
            VkPhysicalDeviceVulkan13Features features13{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES};
            VkPhysicalDeviceVulkan12Features features12{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES,
                                                        &features13};
            VkPhysicalDeviceFeatures2 f{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, &features12};
            vkGetPhysicalDeviceFeatures2(candidate, &f);
            if (p.apiVersion < VK_API_VERSION_1_3 || !features13.dynamicRendering ||
                !features12.shaderBufferInt64Atomics || !f.features.shaderInt64 ||
                !f.features.fragmentStoresAndAtomics || !f.features.shaderStorageImageExtendedFormats ||
                !f.features.robustBufferAccess || p.limits.maxComputeSharedMemorySize < 25600 ||
                p.limits.maxStorageBufferRange < 640 * 1024 * 1024)
                continue;
            vkGetPhysicalDeviceQueueFamilyProperties(candidate, &n, nullptr);
            std::vector<VkQueueFamilyProperties> qs(n);
            vkGetPhysicalDeviceQueueFamilyProperties(candidate, &n, qs.data());
            for (U i = 0; i < n; i++) {
                VkBool32 present = 0;
                VK(vkGetPhysicalDeviceSurfaceSupportKHR(candidate, i, surface, &present));
                auto flags = VK_QUEUE_GRAPHICS_BIT | VK_QUEUE_COMPUTE_BIT;
                int score = p.deviceType == VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU ? 2 : 1;
                if ((qs[i].queueFlags & flags) == flags && present && score > best) {
                    best = score;
                    family = i;
                    card = candidate;
                    name = p.deviceName;
                    timestampPeriod = p.limits.timestampPeriod;
                    validBits = qs[i].timestampValidBits;
                }
            }
        }
        if (!card)
            throw std::runtime_error(
                "Requires Vulkan 1.3, shaderBufferInt64Atomics, large storage buffers and dynamic rendering");
        std::cout << "Vulkan 1.3 | " << name << std::endl;
        vkGetPhysicalDeviceMemoryProperties(card, &memory);
        float priority = 1;
        VkDeviceQueueCreateInfo qi{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO};
        qi.queueCount = 1;
        qi.queueFamilyIndex = family;
        qi.pQueuePriorities = &priority;
        VkPhysicalDeviceFeatures core{};
        core.shaderInt64 = core.fragmentStoresAndAtomics = core.shaderStorageImageExtendedFormats =
            core.robustBufferAccess = VK_TRUE;
        VkPhysicalDeviceVulkan13Features v13{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES};
        v13.dynamicRendering = VK_TRUE;
        VkPhysicalDeviceVulkan12Features v12{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, &v13};
        v12.shaderBufferInt64Atomics = VK_TRUE;
        const char *swap = VK_KHR_SWAPCHAIN_EXTENSION_NAME;
        VkDeviceCreateInfo di{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO, &v12};
        di.pEnabledFeatures = &core;
        di.pQueueCreateInfos = &qi;
        di.queueCreateInfoCount = 1;
        di.enabledExtensionCount = 1;
        di.ppEnabledExtensionNames = &swap;
        VK(vkCreateDevice(card, &di, nullptr, &dev));
        vkGetDeviceQueue(dev, family, 0, &queue);
        VkDescriptorPoolSize sizes[] = {{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 8192},
                                        {VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER, 2048},
                                        {VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 8192},
                                        {VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, 2048},
                                        {VK_DESCRIPTOR_TYPE_SAMPLER, 2048}};
        VkDescriptorPoolCreateInfo pi{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO};
        pi.flags = VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT;
        pi.maxSets = 2048;
        pi.poolSizeCount = std::size(sizes);
        pi.pPoolSizes = sizes;
        VK(vkCreateDescriptorPool(dev, &pi, nullptr, &pool));
        for (auto &s : slots) {
            VkCommandPoolCreateInfo cp{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO};
            cp.queueFamilyIndex = family;
            VK(vkCreateCommandPool(dev, &cp, nullptr, &s.pool));
            VkCommandBufferAllocateInfo alloc{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO};
            alloc.commandPool = s.pool;
            alloc.commandBufferCount = 1;
            VK(vkAllocateCommandBuffers(dev, &alloc, &s.cmd));
            VkFenceCreateInfo fi{VK_STRUCTURE_TYPE_FENCE_CREATE_INFO};
            fi.flags = VK_FENCE_CREATE_SIGNALED_BIT;
            VK(vkCreateFence(dev, &fi, nullptr, &s.done));
            VkSemaphoreCreateInfo si{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
            VK(vkCreateSemaphore(dev, &si, nullptr, &s.ready));
        }
        loadShaders();
    }
    void dropChain() {
        for (auto &t : targets) {
            vkDestroyImageView(dev, t.view, nullptr);
            vkDestroySemaphore(dev, t.rendered, nullptr);
        }
        targets.clear();
        if (chain)
            vkDestroySwapchainKHR(dev, chain, nullptr);
        chain = {};
    }
    ~Graphics() {
        if (dev) {
            vkDeviceWaitIdle(dev);
            for (auto &s : slots) {
                s.keep.clear();
                vkDestroySemaphore(dev, s.ready, nullptr);
                vkDestroyFence(dev, s.done, nullptr);
                vkDestroyCommandPool(dev, s.pool, nullptr);
            }
            for (auto &[key, s] : shaders)
                vkDestroyShaderModule(dev, s.module, nullptr);
            if (queries)
                vkDestroyQueryPool(dev, queries, nullptr);
            vkDestroyDescriptorPool(dev, pool, nullptr);
            dropChain();
            vkDestroyDevice(dev, nullptr);
        }
        if (surface)
            vkDestroySurfaceKHR(instance, surface, nullptr);
        if (debug)
            ((PFN_vkDestroyDebugUtilsMessengerEXT)vkGetInstanceProcAddr(instance, "vkDestroyDebugUtilsMessengerEXT"))(
                instance, debug, nullptr);
        if (instance)
            vkDestroyInstance(instance, nullptr);
    }
    void resize() {
        VK(vkDeviceWaitIdle(dev));
        VkSurfaceCapabilitiesKHR cap{};
        VK(vkGetPhysicalDeviceSurfaceCapabilitiesKHR(card, surface, &cap));
        extent = cap.currentExtent;
        if (!extent.width || !extent.height)
            return;
        U n = 0;
        VK(vkGetPhysicalDeviceSurfaceFormatsKHR(card, surface, &n, nullptr));
        std::vector<VkSurfaceFormatKHR> formats(n);
        VK(vkGetPhysicalDeviceSurfaceFormatsKHR(card, surface, &n, formats.data()));
        auto fmt = std::find_if(formats.begin(), formats.end(), [&](auto f) {
            return f.format == output && f.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR;
        });
        if (fmt == formats.end())
            throw std::runtime_error("BGRA8_UNORM missing from Win32 surface");
        VkSwapchainCreateInfoKHR ci{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
        ci.surface = surface;
        ci.imageFormat = output;
        ci.imageColorSpace = fmt->colorSpace;
        ci.minImageCount = std::max(3u, cap.minImageCount);
        if (cap.maxImageCount)
            ci.minImageCount = std::min(cap.maxImageCount, ci.minImageCount);
        ci.imageExtent = extent;
        ci.imageArrayLayers = 1;
        ci.preTransform = cap.currentTransform;
        ci.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
        captureSupported = !!(cap.supportedUsageFlags & VK_IMAGE_USAGE_TRANSFER_SRC_BIT);
        if (captureSupported)
            ci.imageUsage |= VK_IMAGE_USAGE_TRANSFER_SRC_BIT;
        ci.presentMode = VK_PRESENT_MODE_FIFO_KHR;
        ci.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
        ci.clipped = true;
        ci.oldSwapchain = chain;
        VkSwapchainKHR next{};
        VK(vkCreateSwapchainKHR(dev, &ci, nullptr, &next));
        dropChain();
        chain = next;
        VK(vkGetSwapchainImagesKHR(dev, chain, &n, nullptr));
        std::vector<VkImage> images(n);
        VK(vkGetSwapchainImagesKHR(dev, chain, &n, images.data()));
        targets.resize(n);
        for (U i = 0; i < n; i++) {
            auto &t = targets[i];
            t.image = images[i];
            VkImageViewCreateInfo vi{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO};
            vi.image = t.image;
            vi.viewType = VK_IMAGE_VIEW_TYPE_2D;
            vi.format = output;
            vi.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
            VK(vkCreateImageView(dev, &vi, nullptr, &t.view));
            VkSemaphoreCreateInfo si{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
            VK(vkCreateSemaphore(dev, &si, nullptr, &t.rendered));
        }
        dirty = false;
    }
    Ref hold(const Ref &ref) {
        slot->keep.push_back(ref);
        return ref;
    }
    void barrier() {
        VkMemoryBarrier b{VK_STRUCTURE_TYPE_MEMORY_BARRIER};
        b.srcAccessMask = VK_ACCESS_MEMORY_WRITE_BIT;
        b.dstAccessMask = VK_ACCESS_MEMORY_WRITE_BIT | VK_ACCESS_MEMORY_READ_BIT;
        vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 1, &b, 0,
                             nullptr, 0, nullptr);
    }
    void transition(VkImage image, VkImageLayout old, VkImageLayout next,
                    VkImageSubresourceRange range = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1}) {
        VkImageMemoryBarrier b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER};
        b.srcAccessMask = old == VK_IMAGE_LAYOUT_UNDEFINED ? 0 : VK_ACCESS_MEMORY_WRITE_BIT;
        b.dstAccessMask = VK_ACCESS_MEMORY_WRITE_BIT | VK_ACCESS_MEMORY_READ_BIT;
        b.oldLayout = old;
        b.newLayout = next;
        b.image = image;
        b.subresourceRange = range;
        b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
        vkCmdPipelineBarrier(cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, 0, 0, nullptr,
                             0, nullptr, 1, &b);
    }
    bool begin(bool present = true) {
        slot = &slots[current];
        VK(vkWaitForFences(dev, 1, &slot->done, VK_TRUE, UINT64_MAX));
        slot->keep.clear();
        if (present) {
            if (dirty)
                resize();
            if (dirty)
                return false;
            auto r = vkAcquireNextImageKHR(dev, chain, UINT64_MAX, slot->ready, VK_NULL_HANDLE, &index);
            if (r == VK_ERROR_OUT_OF_DATE_KHR) {
                dirty = true;
                return false;
            }
            if (r == VK_SUBOPTIMAL_KHR)
                dirty = true;
            else
                VK(r);
        }
        VK(vkResetCommandPool(dev, slot->pool, 0));
        cmd = slot->cmd;
        VkCommandBufferBeginInfo bi{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
        VK(vkBeginCommandBuffer(cmd, &bi));
        hasFrame = present;
        if (present)
            transition(targets[index].image, VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL);
        if (measure) {
            markers.clear();
            vkCmdResetQueryPool(cmd, queries, 0, breakdown ? maxQueries : 2);
            vkCmdWriteTimestamp(cmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, queries, 0);
        }
        return true;
    }
    void submit(const std::string &capture = {});
    void loadShaders();
    void allocate(Resource &r, VkMemoryRequirements req, bool host);
    Ref buffer(U size, U usage, bool mapped);
    Ref image(VkFormat fmt, U x, U y, U z, bool volume, U mips, U usage, bool cube);
    Ref view(Ref r, std::string type, U mip, U levels, U layer, U count);
    Ref sampler(bool repeat, bool compare, bool mip);
    Ref pipeline(std::string a, std::string b, VkFormat color, VkFormat depth, bool write, bool strip);
    Ref group(Ref pipe, const std::map<U, Ref> &resources);
    void dispatch(Ref p, Ref group, U x, U y, U z, Ref indirect);
    void draw(Ref p, Ref group, Ref color, Ref depth, bool readonly, U n, U instances, U first, U base, Ref indirect);
    void copyImage(Ref from, Ref to, U src, U dst, U width, U height, U layers);
};
