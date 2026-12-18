//! Magnetic pointer motion in physical desktop pixels. Only the correction
//! is animated, so a fast swipe can always leave a control.
use crate::motion::Rect;
use std::time::{Duration, Instant};

pub type Pixel = (i32, i32);

#[derive(Default)]
struct Pull {
    target: Option<Rect>,
    offset: (f64, f64),
    strength: f64,
}

/// `scale` is the display's DPI scale; `reach` is the remote's snap strength.
fn pull((x, y): Pixel, scale: f64, reach: f64, targets: &[Rect]) -> Pull {
    let (x, y) = (x as f64, y as f64);
    let radius = 28.0 * scale * reach;
    let mut best = (radius * radius, f64::INFINITY);
    let mut result = Pull::default();
    for &r in targets {
        let (l, t, right, bottom) = (r.left as f64, r.top as f64, r.right as f64, r.bottom as f64);
        let (w, h) = (right - l, bottom - t);
        if w < 4.0 * scale || h < 4.0 * scale {
            continue;
        }
        let dx = x.clamp(l, right) - x;
        let dy = y.clamp(t, bottom) - y;
        let distance2 = dx * dx + dy * dy;
        // Prefer the smallest control when several contain the pointer.
        if (distance2, w * h) >= best {
            continue;
        }
        best = (distance2, w * h);
        let inset = 14.0 * scale * reach;
        let (ix, iy) = (inset.min(w / 2.0), inset.min(h / 2.0));
        let u = 1.0 - distance2.sqrt() / radius;
        let strength = u * u * (3.0 - 2.0 * u);
        result = Pull {
            target: Some(r),
            strength,
            offset: ((x.clamp(l + ix, right - ix) - x) * strength, (y.clamp(t + iy, bottom - iy) - y) * strength),
        };
    }
    result
}

pub struct Motion {
    pub free: Pixel,
    position: (f64, f64),
    destination: (f64, f64),
    engaged: Option<Rect>,
    last_tap: Option<Instant>,
    strength: f64,
    pub intensity: f64,
    /// Snap strength multiplier (`SnapStrength::reach`); 1 is Medium.
    pub reach: f64,
}

impl Motion {
    pub fn new(start: Pixel) -> Self {
        let p = (start.0 as f64, start.1 as f64);
        Self { free: start, position: p, destination: p, engaged: None, last_tap: None, strength: 0.0, intensity: 0.0, reach: 1.0 }
    }

    pub fn with_reach(self, reach: f64) -> Self {
        Self { reach, ..self }
    }

    pub fn pixel(&self) -> Pixel {
        (self.position.0.round() as i32, self.position.1.round() as i32)
    }

    /// Returns true once on a strong pull, with hysteresis around the edge.
    pub fn update(&mut self, free: Pixel, scale: f64, targets: &[Rect], now: Instant) -> bool {
        let p = pull(free, scale, self.reach, targets);
        let magnitude = p.offset.0.hypot(p.offset.1);
        self.strength = if magnitude > 0.0 { p.strength } else { 0.0 };
        self.destination = (free.0 as f64 + p.offset.0, free.1 as f64 + p.offset.1);
        let advance =
            |v: f64, old: i32, new: i32, goal: f64| (v + (new as f64 - old as f64)).clamp(v.min(goal), v.max(goal));
        self.position.0 = advance(self.position.0, self.free.0, free.0, self.destination.0);
        self.position.1 = advance(self.position.1, self.free.1, free.1, self.destination.1);
        self.free = free;
        if p.strength <= 0.35 {
            self.engaged = None;
        }
        if p.target == self.engaged || p.strength < 0.8 || magnitude < 2.0 * scale {
            return false;
        }
        self.engaged = p.target;
        if self.last_tap.is_some_and(|last| now.duration_since(last) < Duration::from_millis(150)) {
            return false;
        }
        self.last_tap = Some(now);
        true
    }

    pub fn step(&mut self, seconds: f64, idle: bool) {
        let blend = 1.0 - (-seconds / 0.045).exp();
        self.position.0 += (self.destination.0 - self.position.0) * blend;
        self.position.1 += (self.destination.1 - self.position.1) * blend;
        let level = if idle { 0.0 } else { self.strength };
        self.intensity += (level - self.intensity) * (1.0 - (-seconds / 0.065).exp());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const BUTTON: Rect = Rect { left: 0, top: 0, right: 20, bottom: 20 };

    #[test]
    fn nested_button_wins_and_wide_fields_remain_aimable() {
        let field = Rect { left: -100, top: -20, right: 100, bottom: 30 };
        assert_eq!(pull((4, 10), 1., 1., &[field, BUTTON]).offset, (6., 0.));
        assert_eq!(pull((40, 10), 1., 1., &[field]).offset, (0., 0.));
        assert_eq!(pull((-29, 10), 1., 1., &[BUTTON]).offset, (0., 0.));
        assert!(pull((-29, 10), 2., 1., &[BUTTON]).offset.0 > 0.);
    }

    #[test]
    fn strength_scales_reach() {
        // 20 px outside: Medium (28 px) pulls, Light (~17 px) doesn't
        assert!(pull((-20, 10), 1., 1., &[BUTTON]).offset.0 > 0.);
        assert_eq!(pull((-20, 10), 1., 0.6, &[BUTTON]).offset, (0., 0.));
        // 35 px outside: only Strong (~45 px) reaches
        assert_eq!(pull((-35, 10), 1., 1., &[BUTTON]).offset, (0., 0.));
        assert!(pull((-35, 10), 1., 1.6, &[BUTTON]).offset.0 > 0.);
    }

    #[test]
    fn unsupported_or_clipped_controls_do_not_affect_travel() {
        let mut m = Motion::new((-1200, -30));
        let now = Instant::now();
        let invalid = [Rect { left: 12, right: 3, ..BUTTON }, Rect { bottom: 2, ..BUTTON }];
        assert!(!m.update((3, 4), 1.0, &invalid, now));
        assert_eq!(m.pixel(), (3, 4));
        assert!(!m.update((-800, 4), 2.0, &[], now));
        assert_eq!(m.pixel(), (-800, 4));
    }

    #[test]
    fn a_late_snapshot_can_engage_without_another_phone_delta() {
        let mut m = Motion::new((0, 10));
        let now = Instant::now();
        assert!(!m.update((1, 10), 1., &[], now));
        assert!(m.update((1, 10), 1., &[BUTTON], now));
        assert_eq!(m.pixel(), (1, 10));
        m.step(0.3, false);
        assert_eq!(m.pixel(), (10, 10));
        assert!(!m.update((1, 10), 1., &[], now));
        m.step(0.3, false);
        assert_eq!(m.pixel(), (1, 10));
    }

    #[test]
    fn glide_then_break_free_and_fade() {
        let mut m = Motion::new((-10, 10));
        let now = Instant::now();
        assert!(m.update((-2, 10), 1., &[BUTTON], now));
        assert_eq!(m.pixel(), (-2, 10));
        m.step(0.016, false);
        assert!((0..10).contains(&m.pixel().0));
        assert!(m.intensity > 0.);
        m.step(0.3, false);
        assert_eq!(m.pixel(), (10, 10));
        m.update((70, 10), 1., &[], now);
        m.step(0.4, true);
        assert_eq!(m.pixel(), (70, 10));
        assert!(m.intensity < 0.01);
    }

    #[test]
    fn held_center_and_rapid_switches_do_not_buzz() {
        let mut m = Motion::new((0, 10));
        let now = Instant::now();
        let pair = [BUTTON, Rect { left: 24, right: 44, ..BUTTON }];
        assert!(m.update((1, 10), 1., &pair, now));
        assert!(!m.update((10, 10), 1., &pair, now));
        assert!(!m.update((19, 10), 1., &pair, now));
        assert!(!m.update((25, 10), 1., &pair, now));
        let later = now + Duration::from_millis(200);
        assert!(!m.update((26, 10), 1., &pair, later));
        assert!(m.update((19, 10), 1., &pair, later));
        m.update((-50, 10), 1., &pair, later);
        assert!(m.update((1, 10), 1., &pair, later + Duration::from_secs(1)));
    }
}
