//! Pointer and scroll arithmetic, kept free of Win32 so it is unit tested
//! on any host. Mirrors `MacApp/Services/PointerService.swift`.

/// Wheel units sent per point of scroll. One wheel notch is 120 units and,
/// at the default 3 lines per notch, moves content by roughly 50–60 DIPs in
/// most apps, so 2 units per point keeps content roughly under the finger
/// (60 points of finger travel ≈ one notch). Deltas are sent as they
/// accumulate, not rounded to whole notches, the way a precision touchpad
/// sends them; apps that only understand whole notches add them up.
pub const WHEEL_UNITS_PER_POINT: f64 = 2.0;

/// Carries the sub-unit remainder between steps, so slow, precise motion
/// doesn't round to zero.
#[derive(Debug, Default, Clone, Copy, PartialEq)]
pub struct Accumulator {
    x: f64,
    y: f64,
}

impl Accumulator {
    /// Adds a delta and returns the whole steps to apply now (truncated
    /// toward zero); the fractions stay for the next call.
    pub fn add(&mut self, dx: f64, dy: f64) -> (i32, i32) {
        self.x += dx;
        self.y += dy;
        let step_x = self.x.trunc();
        let step_y = self.y.trunc();
        self.x -= step_x;
        self.y -= step_y;
        (clamp_i32(step_x), clamp_i32(step_y))
    }
}

fn clamp_i32(v: f64) -> i32 {
    v.clamp(i32::MIN as f64, i32::MAX as f64) as i32
}

/// A display's bounds in physical pixels; `right` and `bottom` exclusive.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rect {
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
}

impl Rect {
    pub fn contains(&self, (x, y): (i32, i32)) -> bool {
        x >= self.left && x < self.right && y >= self.top && y < self.bottom
    }
}

/// Keeps the cursor on a display. Moving between displays is allowed; moving
/// off every display clamps to the edge of the display the cursor came from.
pub fn clamp_to_displays(point: (i32, i32), origin: (i32, i32), displays: &[Rect]) -> (i32, i32) {
    if displays.is_empty() || displays.iter().any(|r| r.contains(point)) {
        return point;
    }
    let home = displays.iter().find(|r| r.contains(origin)).unwrap_or(&displays[0]);
    (point.0.clamp(home.left, home.right - 1), point.1.clamp(home.top, home.bottom - 1))
}

/// Remote scroll points → (vertical, horizontal) wheel deltas, before
/// accumulation. Natural scrolling: positive `dy` moves content down, which
/// is a positive (forward, "scroll up") `WHEEL` delta; positive `dx` moves
/// content right, which is a negative (`HWHEEL` "scroll left") delta.
pub fn scroll_to_wheel(dx: f64, dy: f64) -> (f64, f64) {
    (dy * WHEEL_UNITS_PER_POINT, -dx * WHEEL_UNITS_PER_POINT)
}

/// Maps a physical virtual-desktop pixel to `SendInput`'s normalised
/// 0..=65535 absolute coordinate (`MOUSEEVENTF_VIRTUALDESK`). Rounds up so
/// Windows' truncating inverse lands on the same pixel.
pub fn normalize_absolute(pixel: i32, origin: i32, size: i32) -> i32 {
    if size <= 1 {
        return 0;
    }
    let offset = (pixel - origin).clamp(0, size - 1) as i64;
    ((offset * 65536 + size as i64 - 1) / size as i64).min(65535) as i32
}

/// Spotlight hole radius for a display of this height: 13 % of it.
pub fn spotlight_radius(display_height: i32) -> i32 {
    (display_height as f64 * 0.13).round() as i32
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accumulator_keeps_fractions() {
        let mut acc = Accumulator::default();
        assert_eq!(acc.add(0.4, -0.4), (0, 0));
        assert_eq!(acc.add(0.4, -0.4), (0, 0));
        assert_eq!(acc.add(0.4, -0.4), (1, -1));
        // 0.2 left over each way
        assert_eq!(acc.add(0.9, -0.9), (1, -1));
        assert_eq!(acc.add(5.0, 0.0), (5, 0));
        assert_eq!(acc.add(-0.5, 0.5), (0, 0));
        assert_eq!(acc.add(-0.8, 0.0), (-1, 0));
    }

    #[test]
    fn accumulator_slow_motion_adds_up() {
        let mut acc = Accumulator::default();
        let total: i32 = (0..100).map(|_| acc.add(0.1, 0.0).0).sum();
        assert!((9..=10).contains(&total), "{total}");
    }

    #[test]
    fn clamp_single_display() {
        let d = [Rect { left: 0, top: 0, right: 1920, bottom: 1080 }];
        assert_eq!(clamp_to_displays((100, 100), (90, 90), &d), (100, 100));
        assert_eq!(clamp_to_displays((-5, 2000), (0, 1000), &d), (0, 1079));
        assert_eq!(clamp_to_displays((5000, -1), (1900, 0), &d), (1919, 0));
    }

    #[test]
    fn clamp_crosses_between_displays() {
        let d = [
            Rect { left: 0, top: 0, right: 1920, bottom: 1080 },
            Rect { left: 1920, top: -200, right: 4480, bottom: 1240 },
        ];
        assert_eq!(clamp_to_displays((1925, -100), (1915, 10), &d), (1925, -100));
        // Off every display: clamp to the display the cursor was on.
        assert_eq!(clamp_to_displays((100, -50), (100, 10), &d), (100, 0));
        assert_eq!(clamp_to_displays((5000, 1300), (4000, 1200), &d), (4479, 1239));
    }

    #[test]
    fn scroll_direction_is_natural() {
        let (wheel, hwheel) = scroll_to_wheel(0.0, 10.0);
        assert!(wheel > 0.0 && hwheel == 0.0);
        let (wheel, hwheel) = scroll_to_wheel(10.0, 0.0);
        assert!(wheel == 0.0 && hwheel < 0.0);
        assert_eq!(scroll_to_wheel(-3.0, -60.0), (-120.0, 6.0));
    }

    #[test]
    fn absolute_normalisation_round_trips() {
        for (origin, size) in [(0, 1920), (-1920, 4480), (0, 3840), (-2560, 7680), (0, 1366)] {
            for pixel in [origin, origin + 1, origin + size / 2, origin + size - 2, origin + size - 1] {
                let n = normalize_absolute(pixel, origin, size) as i64;
                assert!((0..=65535).contains(&n));
                // Windows maps back with floor(n * size / 65536).
                let back = (n * size as i64 / 65536) as i32 + origin;
                assert_eq!(back, pixel, "origin {origin} size {size}");
            }
        }
    }

    #[test]
    fn radius() {
        assert_eq!(spotlight_radius(1080), 140);
        assert_eq!(spotlight_radius(2160), 281);
    }
}
