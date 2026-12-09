//! Helpers de concurrence asynchrone bornée pour ménager la Freebox et l'API TMDB.

use futures_util::stream::{self, StreamExt};
pub async fn run_bounded<I, F, Fut>(items: I, max_concurrency: usize, f: F) -> Vec<Fut::Output>
where
    I: IntoIterator,
    F: FnMut(I::Item) -> Fut,
    Fut: Future,
{
    let limit = max_concurrency.max(1);
    stream::iter(items)
        .map(f)
        .buffer_unordered(limit)
        .collect()
        .await
}

#[cfg(test)]
#[path = "tests/concurrency.rs"]
mod tests;
