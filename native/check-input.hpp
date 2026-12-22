#pragma once
// Exercise the real message queue just after the first poll. Only the hidden
// check window receives these messages. No cursor movement or mouse capture.
namespace input_check {
constexpr int descend = 60, release = 105, frames = 120;
inline void post(Window &win, int i) {
    auto send = [&](UINT msg, WPARAM w, LPARAM l = 0) {
        if (!PostMessage(win.hwnd, msg, w, l))
            throw std::runtime_error("Cannot queue test input");
    };
    if (i == 0)
        send(WM_KEYDOWN, VK_F5);
    if (i == 5) {
        win.dragging = true;
        win.x = win.y = 100;
        send(WM_MOUSEMOVE, MK_LBUTTON, MAKELPARAM(112, 96));
        send(WM_MOUSEWHEEL, MAKEWPARAM(0, WHEEL_DELTA));
    }
    if (i == 6) {
        win.dragging = false;
        send(WM_MOUSEWHEEL, MAKEWPARAM(0, -WHEEL_DELTA));
    }
    if (i == descend)
        send(WM_KEYDOWN, 'C');
    if (i == release)
        send(WM_KEYUP, 'C');
}
inline void check(const Window &win, int i, const std::string &event) {
    if (event != (i == 0 ? "ground" : "") ||
        win.held != (i >= descend && i < release ? 1u << 5 : 0u) ||
        win.dx != (i == 5 ? 12 : 0) || win.dy != (i == 5 ? -4 : 0) ||
        win.wheel != (i == 5 ? -WHEEL_DELTA : i == 6 ? WHEEL_DELTA : 0))
        throw std::runtime_error("Input late, lost or repeated on frame " + std::to_string(i));
}
} // namespace input_check
