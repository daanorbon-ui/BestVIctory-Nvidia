//! Shared, opt-in CPU budget for retryable texture staging across recording threads.
//! Mandatory bake inputs are excluded by the caller. One texture is indivisible,
//! so this is an admission budget, not a hard frame deadline.
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

#[derive(Default)]
struct Budget {
    frame: Option<u64>,
    charged: Duration,
}

impl Budget {
    fn reserve(&mut self, frame: u64, limit: Duration) -> Duration {
        if self.frame.is_some_and(|current| frame < current) {
            return Duration::ZERO;
        }
        if self.frame != Some(frame) {
            self.frame = Some(frame);
            self.charged = Duration::ZERO;
        }
        let grant = limit.saturating_sub(self.charged);
        self.charged = self.charged.saturating_add(grant);
        grant
    }

    fn finish(&mut self, frame: u64, grant: Duration, elapsed: Duration) {
        if self.frame == Some(frame) {
            // Charge overruns too: a single large texture must not buy more work.
            self.charged = self.charged.saturating_sub(grant).saturating_add(elapsed);
        }
    }
}

static BUDGET: Mutex<Budget> = Mutex::new(Budget { frame: None, charged: Duration::ZERO });

pub(crate) struct Lease {
    frame: u64,
    grant: Duration,
    started: Instant,
}

impl Lease {
    pub(crate) fn remaining(&self) -> Duration {
        self.grant.saturating_sub(self.started.elapsed())
    }
}

impl Drop for Lease {
    fn drop(&mut self) {
        BUDGET.lock().unwrap_or_else(|e| e.into_inner()).finish(self.frame, self.grant, self.started.elapsed());
    }
}

pub(crate) fn acquire(frame: u64) -> Option<Lease> {
    static LIMIT: OnceLock<Option<Duration>> = OnceLock::new();
    let limit = (*LIMIT.get_or_init(|| {
        std::env::var("VICTORY_TEXTURE_FRAME_MS").ok()?.trim().parse::<u64>().ok().map(Duration::from_millis)
    }))?;
    let grant = BUDGET.lock().unwrap_or_else(|e| e.into_inner()).reserve(frame, limit);
    Some(Lease { frame, grant, started: Instant::now() })
}

#[cfg(test)]
mod tests {
    use super::*;
    fn ms(n: u64) -> Duration { Duration::from_millis(n) }

    #[test]
    fn concurrent_pass_cannot_spend_an_outstanding_reservation() {
        let mut b = Budget::default();
        let first = b.reserve(1, ms(6));
        assert_eq!(first, ms(6));
        let other = b.reserve(1, ms(6));
        assert_eq!(other, Duration::ZERO);
        b.finish(1, other, ms(1));
        b.finish(1, first, ms(2));
        assert_eq!(b.reserve(1, ms(6)), ms(3));
    }

    #[test]
    fn sequential_passes_share_remaining_time_and_charge_overruns() {
        let mut b = Budget::default();
        let first = b.reserve(1, ms(6));
        b.finish(1, first, ms(2));
        let second = b.reserve(1, ms(6));
        assert_eq!(second, ms(4));
        b.finish(1, second, ms(8));
        assert_eq!(b.reserve(1, ms(6)), Duration::ZERO);
    }

    #[test]
    fn old_frame_completion_cannot_refund_new_frame() {
        let mut b = Budget::default();
        let old = b.reserve(1, ms(6));
        assert_eq!(b.reserve(2, ms(6)), ms(6));
        b.finish(1, old, ms(1));
        assert_eq!(b.reserve(1, ms(6)), Duration::ZERO);
        assert_eq!(b.reserve(2, ms(6)), Duration::ZERO);
        assert_eq!(b.reserve(3, ms(6)), ms(6));
    }

    #[test]
    fn zero_budget_admits_no_work() {
        assert_eq!(Budget::default().reserve(1, Duration::ZERO), Duration::ZERO);
    }
}
