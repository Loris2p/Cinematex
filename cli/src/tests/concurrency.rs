use super::*;
use std::sync::atomic::{AtomicUsize, Ordering};
use tokio::time::{Duration, sleep};

#[tokio::test]
async fn run_bounded_enforces_limit_and_runs_concurrently() {
    let in_flight = AtomicUsize::new(0);
    let peak = AtomicUsize::new(0);

    let mut results = run_bounded(0usize..12, 3, |item| {
        let in_flight = &in_flight;
        let peak = &peak;
        async move {
            let current = in_flight.fetch_add(1, Ordering::SeqCst) + 1;
            peak.fetch_max(current, Ordering::SeqCst);
            sleep(Duration::from_millis(20)).await;
            in_flight.fetch_sub(1, Ordering::SeqCst);
            item * 2
        }
    })
    .await;

    results.sort_unstable();
    let max_seen = peak.load(Ordering::SeqCst);
    assert_eq!(in_flight.load(Ordering::SeqCst), 0);
    assert!(max_seen <= 3, "peak concurrency exceeded limit: {max_seen}");
    assert!(
        max_seen > 1,
        "expected concurrent execution, peak was {max_seen}"
    );
    assert_eq!(results, (0..12).map(|x| x * 2).collect::<Vec<_>>());
}

#[tokio::test]
async fn run_bounded_empty_input_returns_empty_vec() {
    let results = run_bounded(std::iter::empty::<usize>(), 4, |x| async move { x }).await;
    assert!(results.is_empty());
}

#[tokio::test]
async fn run_bounded_zero_concurrency_clamps_to_one() {
    let in_flight = AtomicUsize::new(0);
    let peak = AtomicUsize::new(0);

    let mut results = run_bounded(0usize..4, 0, |item| {
        let in_flight = &in_flight;
        let peak = &peak;
        async move {
            let current = in_flight.fetch_add(1, Ordering::SeqCst) + 1;
            peak.fetch_max(current, Ordering::SeqCst);
            sleep(Duration::from_millis(10)).await;
            in_flight.fetch_sub(1, Ordering::SeqCst);
            item
        }
    })
    .await;

    results.sort_unstable();
    assert_eq!(peak.load(Ordering::SeqCst), 1);
    assert_eq!(in_flight.load(Ordering::SeqCst), 0);
    assert_eq!(results, vec![0, 1, 2, 3]);
}

#[tokio::test]
async fn run_bounded_preserves_partial_errors_without_aborting() {
    let results: Vec<Result<usize, &'static str>> = run_bounded(0usize..5, 2, |item| async move {
        if item == 2 { Err("boom") } else { Ok(item) }
    })
    .await;

    assert_eq!(results.len(), 5);
    let mut oks = Vec::new();
    let mut errs = 0usize;
    for res in results {
        match res {
            Ok(v) => oks.push(v),
            Err(e) => {
                assert_eq!(e, "boom");
                errs += 1;
            }
        }
    }
    oks.sort_unstable();
    assert_eq!(oks, vec![0, 1, 3, 4]);
    assert_eq!(errs, 1);
}
