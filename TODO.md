## Source coverage

- [ ] Confirm direct runner connectivity for DuckDuckBot and DuckAssistBot.
- [ ] Recheck Meta, Imgix, Twitter/X and WebPageTest for publisher feeds. Track Yandex's documented DNS verification, and revisit Freshping only if a supported service feed is available.
- [x] Add Bytespider from ByteDance's Toutiao documentation. Its page documents the ranges for Toutiao Search only, but Bytespider is widely observed collecting AI training data, so the feed is typed `ai-training-crawler` and `mixed-pool` in tier 3.
- [ ] Consider a more portable way to record actual proxy use when curl is older than 8.7.0; current metadata records it as unknown.
