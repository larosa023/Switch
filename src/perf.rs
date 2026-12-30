//! Frame timing for the benchmark workflow (`.github/workflows/bench.yml`).
//!
//! Only active in builds made with `--features perf`. In normal builds every
//! function here is an empty inline stub, so release builds are unchanged.
//! With the feature on, each switcher session appends one CSV line to the
//! file named by `SWITCH_PERF_FILE`:
//! frames, render avg/p95/max (µs), frame interval avg/p95/max (ms), thumbnail
//! update avg (µs).

#[cfg(feature = "perf")]
mod imp {
    use std::cell::RefCell;
    use std::io::Write;
    use std::time::Instant;

    #[derive(Default)]
    struct Stats {
        last_frame: Option<Instant>,
        intervals_ms: Vec<f32>,
        render_us: Vec<f32>,
        thumbs_us: Vec<f32>,
    }

    thread_local! {
        static S: RefCell<Stats> = RefCell::new(Stats::default());
    }

    pub fn render(us: f32) {
        S.with(|s| s.borrow_mut().render_us.push(us));
    }

    pub fn thumbs(us: f32) {
        S.with(|s| s.borrow_mut().thumbs_us.push(us));
    }

    /// An animation run starts: don't count the idle gap before it.
    pub fn anim_start() {
        S.with(|s| s.borrow_mut().last_frame = None);
    }

    /// One animation frame went out.
    pub fn frame() {
        S.with(|s| {
            let mut s = s.borrow_mut();
            let now = Instant::now();
            if let Some(t) = s.last_frame {
                s.intervals_ms.push((now - t).as_secs_f32() * 1000.0);
            }
            s.last_frame = Some(now);
        });
    }

    fn stats(v: &mut [f32]) -> (f32, f32, f32) {
        if v.is_empty() {
            return (0.0, 0.0, 0.0);
        }
        v.sort_by(|a, b| a.partial_cmp(b).unwrap());
        let avg = v.iter().sum::<f32>() / v.len() as f32;
        let p95 = v[((v.len() as f32 * 0.95) as usize).min(v.len() - 1)];
        (avg, p95, v[v.len() - 1])
    }

    pub fn session_end() {
        let Some(path) = std::env::var_os("SWITCH_PERF_FILE") else { return };
        S.with(|s| {
            let mut s = s.borrow_mut();
            let frames = s.render_us.len();
            let (ra, rp, rm) = stats(&mut s.render_us);
            let (ia, ip, im) = stats(&mut s.intervals_ms);
            let (ta, _, _) = stats(&mut s.thumbs_us);
            if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
                let _ = writeln!(f, "{frames},{ra:.1},{rp:.1},{rm:.1},{ia:.2},{ip:.2},{im:.2},{ta:.1}");
            }
            *s = Stats::default();
        });
    }
}

#[cfg(feature = "perf")]
pub use imp::*;

#[cfg(not(feature = "perf"))]
mod stub {
    #[inline(always)]
    pub fn render(_: f32) {}
    #[inline(always)]
    pub fn thumbs(_: f32) {}
    #[inline(always)]
    pub fn anim_start() {}
    #[inline(always)]
    pub fn frame() {}
    #[inline(always)]
    pub fn session_end() {}
}

#[cfg(not(feature = "perf"))]
pub use stub::*;

/// Times a block when the `perf` feature is on; free otherwise.
#[macro_export]
macro_rules! perf_time {
    ($sink:path, $body:block) => {{
        #[cfg(feature = "perf")]
        let __t = std::time::Instant::now();
        let __r = $body;
        #[cfg(feature = "perf")]
        $sink(__t.elapsed().as_secs_f32() * 1e6);
        __r
    }};
}
