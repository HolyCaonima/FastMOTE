#include "script.hpp"
#include <windowsx.h>
#include <deque>
#include <filesystem>

struct Setting {
    const wchar_t *label;
    const char *key;
};
constexpr Setting settings[]{{L"云量", "coverage"},    {L"云底 m", "base"},   {L"云厚 m", "thickness"},
                             {L"雾密度", "density"},   {L"雾厚 m", "depth"},  {L"云密度", "cloud"},
                             {L"薄烟", "plume"},       {L"风速 m/s", "wind"}, {L"风向 °", "bearing"},
                             {L"多次散射", "scatter"}, {L"光束", "shafts"},   {L"对流", "convection"},
                             {L"太阳时", "time"},     {L"薄烟相函数 g", "smokeG"}, {L"云边细节", "cloudDetail"}};
struct Window {
    HWND hwnd{};
    HMENU menu = CreateMenu(), params = CreatePopupMenu();
    std::map<U, std::string> actions;
    std::deque<std::string> events;
    std::wstring status;
    std::wstring title;
    U held{};
    int x{}, y{}, dx{}, dy{}, wheel{};
    bool dragging = false, closed = false, changed = true, fullscreen = false;
    RECT previous{};
    void add(HMENU parent, const wchar_t *label, std::string action) {
        U id = U(actions.size() + 1);
        actions[id] = std::move(action);
        AppendMenu(parent, MF_STRING, id, label);
    }
    void buildMenu() {
        auto views = CreatePopupMenu(), weather = CreatePopupMenu(), controls = CreatePopupMenu();
        add(menu, L"连续降落 (3)", "flight");
        AppendMenu(menu, MF_POPUP, UINT_PTR(views), L"视角");
        add(views, L"轨道\tO", "orbit");
        add(views, L"远距光程 3.6 万 / 38.44 万 / 100 万公里\tF7", "distant");
        add(views, L"高空交界\tF1", "join");
        add(views, L"云顶\tF2", "deck");
        add(views, L"云中\tF3", "cloud");
        add(views, L"低空\tF4", "mist");
        add(views, L"地面\tF5", "ground");
        add(views, L"气候虚拟页与介质八叉树剖面\tF6", "section");
        AppendMenu(menu, MF_POPUP, UINT_PTR(weather), L"天气");
        add(weather, L"积云", "preset-cumulus");
        add(weather, L"云海", "preset-inverted");
        add(weather, L"流雾", "preset-banks");
        add(weather, L"风暴锋面", "preset-storm");
        add(weather, L"清晨低云", "preset-stratus");
        add(weather, L"雨后日落", "preset-sunset");
        add(weather, L"云雾落地", "preset-landing");
        add(weather, L"风中薄烟", "preset-plume");
        AppendMenu(weather, MF_SEPARATOR, 0, nullptr);
        add(weather, L"天气循环\t1", "cycle");
        add(weather, L"开关天气\tY", "weather");
        add(weather, L"时域重建\tQ", "history");
        add(menu, L"降云成雾 (Z)", "lower");
        add(menu, L"放置薄烟 (2)", "smoke");
        add(menu, L"重叠烟团 (4)", "puffs");
        add(menu, L"冻结 (E)", "freeze");
        AppendMenu(menu, MF_POPUP, UINT_PTR(params), L"参数");
        for (auto s : settings) {
            auto item = CreatePopupMenu();
            AppendMenu(params, MF_POPUP, UINT_PTR(item), s.label);
            add(item, L"增加", std::string("+") + s.key);
            add(item, L"减少", std::string("-") + s.key);
        }
        add(menu, L"重置 (R)", "reset");
        AppendMenu(menu, MF_POPUP, UINT_PTR(controls), L"操作");
        AppendMenu(controls, MF_STRING | MF_DISABLED, 0, L"按住左键拖动视角，滚轮调速");
        AppendMenu(controls, MF_STRING | MF_DISABLED, 0, L"WASD 移动，空格上升，C 下降");
        AppendMenu(controls, MF_STRING | MF_DISABLED, 0, L"F11 切换全屏，Esc 退出");
    }
    void update(std::string data) {
        std::istringstream is(data);
        std::string field;
        std::getline(is, field, ';');
        auto next = std::wstring(field.begin(), field.end());
        if (status != next) {
            status = next;
            SetWindowText(hwnd, (title + status).c_str());
        }
        for (U i = 0; i < std::size(settings) && std::getline(is, field, ';'); i++) {
            auto s = std::wstring(settings[i].label) + L"     " + std::wstring(field.begin(), field.end());
            MENUITEMINFO info{sizeof(info)};
            info.fMask = MIIM_STRING;
            info.dwTypeData = s.data();
            SetMenuItemInfo(params, i, TRUE, &info);
        }
    }
    void toggle() {
        fullscreen = !fullscreen;
        if (fullscreen) {
            GetWindowRect(hwnd, &previous);
            MONITORINFO m{sizeof(m)};
            GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &m);
            SetMenu(hwnd, nullptr);
            SetWindowLongPtr(hwnd, GWL_STYLE, WS_POPUP | WS_VISIBLE);
            auto r = m.rcMonitor;
            SetWindowPos(hwnd, HWND_TOP, r.left, r.top, r.right - r.left, r.bottom - r.top, SWP_FRAMECHANGED);
        } else {
            SetWindowLongPtr(hwnd, GWL_STYLE, WS_OVERLAPPEDWINDOW | WS_VISIBLE);
            SetMenu(hwnd, menu);
            SetWindowPos(hwnd, nullptr, previous.left, previous.top, previous.right - previous.left,
                         previous.bottom - previous.top, SWP_FRAMECHANGED | SWP_NOZORDER);
        }
    }
    LRESULT message(UINT m, WPARAM w, LPARAM l) {
        static const std::map<int, std::string> commands{
            {'1', "cycle"},  {'2', "smoke"},   {'3', "flight"}, {'4', "puffs"},  {'O', "orbit"},   {'R', "reset"},
            {'Z', "lower"},  {'Y', "weather"}, {'Q', "history"}, {'E', "freeze"},  {VK_F1, "join"},
            {VK_F2, "deck"}, {VK_F3, "cloud"}, {VK_F4, "mist"},  {VK_F5, "ground"}, {VK_F6, "section"},
            {VK_F7, "distant"}};
        switch (m) {
        case WM_CLOSE:
            closed = true;
            return 0;
        case WM_SIZE:
            changed = true;
            return 0;
        case WM_COMMAND:
            if (actions.contains(LOWORD(w)))
                events.push_back(actions[LOWORD(w)]);
            return 0;
        case WM_KILLFOCUS:
            held = 0;
            dx = dy = wheel = 0;
            dragging = false;
            return 0;
        case WM_CAPTURECHANGED:
            dragging = false;
            return 0;
        case WM_LBUTTONDOWN:
            dragging = true;
            SetCapture(hwnd);
            x = GET_X_LPARAM(l);
            y = GET_Y_LPARAM(l);
            return 0;
        case WM_LBUTTONUP:
            dragging = false;
            ReleaseCapture();
            return 0;
        case WM_MOUSEMOVE:
            if (dragging) {
                int u = GET_X_LPARAM(l), v = GET_Y_LPARAM(l);
                dx += u - x;
                dy += v - y;
                x = u;
                y = v;
            }
            return 0;
        case WM_MOUSEWHEEL:
            wheel -= GET_WHEEL_DELTA_WPARAM(w);
            return 0;
        case WM_KEYDOWN:
        case WM_KEYUP: {
            const int keys[]{'W', 'A', 'S', 'D', VK_SPACE, 'C', VK_SHIFT};
            for (U i = 0; i < std::size(keys); i++)
                if (keys[i] == w) {
                    if (m == WM_KEYUP)
                        held &= ~(1u << i);
                    else
                        held |= 1u << i;
                }
            if (m == WM_KEYDOWN && !(l & (1 << 30))) {
                if (w == VK_ESCAPE) {
                    if (fullscreen)
                        toggle();
                    else
                        closed = true;
                }
                if (w == VK_F11)
                    toggle();
                if (commands.contains(int(w)))
                    events.push_back(commands.at(int(w)));
            }
            return 0;
        }
        }
        return DefWindowProc(hwnd, m, w, l);
    }
    void create(U width, U height, bool hidden) {
        buildMenu();
        WNDCLASS c{};
        c.hInstance = GetModuleHandle(nullptr);
        c.lpszClassName = L"FastMOTEVulkan";
        c.hCursor = LoadCursor(nullptr, IDC_ARROW);
        c.hbrBackground = (HBRUSH)GetStockObject(BLACK_BRUSH);
        c.lpfnWndProc = [](HWND hwnd, UINT m, WPARAM w, LPARAM l) -> LRESULT {
            if (m == WM_NCCREATE) {
                auto self = static_cast<Window *>(reinterpret_cast<CREATESTRUCT *>(l)->lpCreateParams);
                self->hwnd = hwnd;
                SetWindowLongPtr(hwnd, GWLP_USERDATA, LONG_PTR(self));
            }
            auto self = reinterpret_cast<Window *>(GetWindowLongPtr(hwnd, GWLP_USERDATA));
            return self ? self->message(m, w, l) : DefWindowProc(hwnd, m, w, l);
        };
        if (!RegisterClass(&c))
            throw std::runtime_error("Window class registration failed");
        RECT r{0, 0, LONG(width), LONG(height)};
        AdjustWindowRect(&r, WS_OVERLAPPEDWINDOW, TRUE);
        if (!CreateWindow(c.lpszClassName, L"FastMOTE  |  Vulkan  |  正在加载星球和天气…", WS_OVERLAPPEDWINDOW,
                          CW_USEDEFAULT, CW_USEDEFAULT, r.right - r.left, r.bottom - r.top, nullptr, menu, c.hInstance,
                          this))
            throw std::runtime_error("Cannot open the Vulkan window");
        if (!hidden) {
            ShowWindow(hwnd, SW_SHOW);
            UpdateWindow(hwnd);
        }
    }
    void poll() {
        MSG msg;
        while (PeekMessage(&msg, nullptr, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT)
                closed = true;
            TranslateMessage(&msg);
            DispatchMessage(&msg);
        }
    }
    ~Window() {
        if (hwnd)
            DestroyWindow(hwnd);
    }
};

#include "check-input.hpp"

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR command, int) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    std::wstring args(command);
    auto has = [&](auto option) { return args.find(option) != args.npos; };
    const bool verify = has(L"--verify");
    const bool inputCheck = has(L"--check-input");
    const bool film = has(L"--film"), bench = has(L"--benchmark");
    const bool plumeBench = bench && has(L"--smoke");
    const bool test = verify || has(L"--check") || film || bench;
    std::ofstream log;
    if (test) {
        log.open(film ? "native-film.log" : bench ? "native-bench.log" : "native-check.log");
        std::cout.rdbuf(log.rdbuf());
        std::cerr.rdbuf(log.rdbuf());
    }
    struct Streams {
        ~Streams() {
            std::cout.rdbuf(nullptr);
            std::cerr.rdbuf(nullptr);
        }
    } restore;
    try {
        Window win;
        win.create(film || bench ? 1920 : test ? 960 : 1440, film || bench ? 1080 : test ? 540 : 810, test);
        Graphics g;
        g.open(win.hwnd, has(L"--validation"));
        if (bench) {
            g.enableTimer(has(L"--passes"));
            std::cout << "Route " << (plumeBench ? "smoke" : "descent") << std::endl;
        }
        Script script(g);
        std::string quality = has(L"--ultra") ? "ultra" : has(L"--fast") ? "fast" : "balanced";
        win.title = L"FastMOTE  |  Vulkan  |  " + std::wstring(g.name.begin(), g.name.end()) + L"  |  " +
                    std::wstring(quality.begin(), quality.end()) + L"  |  ";
        g.begin(false);
        g.poll = [&win] { win.poll(); };
        script.init(quality, verify);
        g.submit();
        std::cout << "Pipelines ready" << std::endl;
        using Clock = std::chrono::steady_clock;
        auto last = Clock::now();
        for (int i = 0; !verify && !win.closed;) {
            win.poll();
            if (win.closed)
                break;
            if (IsIconic(win.hwnd)) {
                WaitMessage();
                continue;
            }
            // Recreate the swapchain and image-dependent descriptor sets twice
            // while the automated window is hidden. Restore its capture size.
            if (test && !film && !bench && !inputCheck && (i == 12 || i == 25)) {
                RECT box{};
                GetWindowRect(win.hwnd, &box);
                int delta = i == 12 ? 64 : -64;
                SetWindowPos(win.hwnd, nullptr, 0, 0, box.right - box.left + delta, box.bottom - box.top + delta,
                             SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE);
            }
            if (win.changed) {
                g.dirty = true;
                win.changed = false;
            }
            g.measure = bench && i >= 90;
            if (inputCheck)
                input_check::post(win, i);
            if (!g.begin()) {
                Sleep(15);
                continue;
            }
            // The fence and image acquisition may have taken a refresh or
            // more. Sample the messages that arrived during that wait too.
            win.poll();
            auto now = Clock::now();
            double dt =
                test ? 1.0 / 30 : std::clamp(std::chrono::duration<double>(now - last).count(), 0.0001, 1.0 / 15);
            last = now;
            std::string event, capture;
            if (!win.events.empty()) {
                event = win.events.front();
                win.events.pop_front();
            }
            if (film || bench) {
                if (g.extent.width != 1920 || g.extent.height != 1080)
                    throw std::runtime_error("1920 x 1080 client area required");
                if (i == 0)
                    event = plumeBench ? "ground" : "orbit";
                if (plumeBench && i == 45)
                    event = "smoke";
                if (!plumeBench && i == 90)
                    event = "flight";
                if (bench && !plumeBench && i >= 90)
                    dt = .1;
                if (film && i >= 90)
                    capture = "-";
                if (film && i == 810)
                    event = "smoke";
            } else if (inputCheck) {
                input_check::check(win, i, event);
            } else if (test) {
                if (i == 45)
                    event = "orbit";
                if (i == 50 || i == 54)
                    event = "weather";
                if (i == 55 || i == 57)
                    event = "section";
                if (i == 60)
                    event = "join";
                if (i == 85)
                    event = "cloud";
                if (i == 105)
                    event = "ground";
                if (i == 160)
                    event = "smoke";
                if (i == 213 || i == 222)
                    event = "puffs";
                if (i == 230)
                    event = "freeze";
                if (i == 231)
                    event = "section";
                if (i == 233)
                    event = "reset";
                if (i == 235)
                    event = "flight";
                if (i == 240 || i == 252 || i == 264)
                    event = "distant";
                if (i == 276)
                    event = "orbit";
                if (i == 44 || i == 53 || i == 56 || i == 59 || i == 84 || i == 104 || i == 159 || i == 219 || i == 229 ||
                    i == 232 || i == 239 || i == 251 || i == 263 || i == 275 || i == 287)
                    capture = "vk-" + std::to_string(i) + ".bmp";
            }
            // Creating a pipeline may pump messages inside the script. Leave
            // any new deltas there for the next frame.
            const int dx = win.dx, dy = win.dy, wheel = win.wheel;
            win.dx = win.dy = win.wheel = 0;
            auto status = script.frame(dt, event, win.held, dx, dy, wheel);
            g.submit(capture);
            if (inputCheck) {
                std::cout << "Input " << i << " " << status.substr(0, status.find(';')) << '\n';
                if (i + 1 == input_check::frames)
                    break;
            }
            if (g.measure)
                std::cout << "ms " << g.elapsed << '\n';
            if (!film && !capture.empty())
                std::cout << capture << " " << status << std::endl;
            if (i % 8 == 0 || !event.empty())
                win.update(status);
            ++i;
            if (test && i >= (film ? 990 : bench ? 330 : 288))
                break;
        }
        VK(vkDeviceWaitIdle(g.dev));
        std::cout << "Validation errors: " << g.validationErrors << std::endl;
        if (g.validationErrors)
            return 2;
        return 0;
    } catch (const std::exception &e) {
        if (test)
            std::cerr << e.what() << std::endl;
        else
            MessageBoxA(nullptr, e.what(), "FastMOTE - Vulkan", MB_OK | MB_ICONERROR);
        return 1;
    }
}
