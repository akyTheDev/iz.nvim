# Changelog

## [3.0.0](https://github.com/akyTheDev/iz.nvim/compare/v2.1.0...v3.0.0) (2026-12-23)


### ⚠ BREAKING CHANGES

* session.json moves to schema version 3, which iz 2.x can't open. Run :IzInstallClaude again to update the /iz skill.

### Features

* review worktrees, walk the queue with two keys, and ask without changes ([#12](https://github.com/akyTheDev/iz.nvim/issues/12)) ([739d426](https://github.com/akyTheDev/iz.nvim/commit/739d426d3c2688774fd0bbef5866a063e65882a7))

## [2.1.0](https://github.com/akyTheDev/iz.nvim/compare/v2.0.0...v2.1.0) (2026-11-13)


### Features

* a comment editor that shows what you answer, without completion popups ([#8](https://github.com/akyTheDev/iz.nvim/issues/8)) ([e65478a](https://github.com/akyTheDev/iz.nvim/commit/e65478ae37ec7f07cfebfda05f655a078a00afa8))

## [2.0.0](https://github.com/akyTheDev/iz.nvim/compare/v1.1.0...v2.0.0) (2026-11-13)


### ⚠ BREAKING CHANGES

* session.json is now schema version 2 (Co-reviewer messages and Summaries). Version 1 sessions load and are upgraded on save, but older iz versions refuse sessions written by this one. Run :IzInstallClaude once to install the new skills.

### Features

* co-reviewer, summaries, reading tab and review UI fixes ([#6](https://github.com/akyTheDev/iz.nvim/issues/6)) ([274c1e1](https://github.com/akyTheDev/iz.nvim/commit/274c1e14b475c6a5cc362fe3adea35ea0bdcb43c))

## [1.1.0](https://github.com/akyTheDev/iz.nvim/compare/v1.0.1...v1.1.0) (2026-11-13)


### Features

* preview files from the list and a roomier thread float ([#3](https://github.com/akyTheDev/iz.nvim/issues/3)) ([41b3561](https://github.com/akyTheDev/iz.nvim/commit/41b35615ef51d60f0cc9bf0d6a1833e4d7346ff8))

## [1.0.1](https://github.com/akyTheDev/iz.nvim/compare/v1.0.0...v1.0.1) (2026-11-12)


### Bug Fixes

* drop the unused snacks.nvim health check ([a6308ae](https://github.com/akyTheDev/iz.nvim/commit/a6308ae21d25f837fe131436485b86948e114df7))

## 1.0.0 (2026-11-12)


### Features

* ? lists the keys of the current window ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* &lt;CR&gt; in the file list moves to the file's first hunk; &lt;leader&gt;il goes back ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* &lt;CR&gt; in the panel and &lt;leader&gt;ik in the diff open a comment's whole thread ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* &lt;leader&gt;ip moves into the panel, on the comment of the current diff line ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* a lost anchor reads "line changed" when the agent addressed the comment ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* implement iz.nvim MVP ([eddfa22](https://github.com/akyTheDev/iz.nvim/commit/eddfa2296646d17eb618ed6ab78b0f8fe92eed04))
* inline comments are one line cut to the window width ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* the file list title shows hunks staged out of all and open comments ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* the panel wraps messages and shows the first and last one per comment ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
* thread view and easier navigation in the workspace ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))


### Bug Fixes

* &lt;leader&gt;if, ip, il and iq work in the file list and the panel ([f0c04f5](https://github.com/akyTheDev/iz.nvim/commit/f0c04f5549e9b3fd5f763438d85e6b29c9894719))
