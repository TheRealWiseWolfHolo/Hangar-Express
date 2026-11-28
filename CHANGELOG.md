# Changelog

## v1.1.2 — In development

### English

- Open a Buy Back item to load its current RSI price and contents. Start checkout from the detail page.
- Show the source and target ships for CCU buybacks and look up the current price for the selected upgrade before checkout.
- Center the Buy Back loading indicator. Keep valid CCU quotes when contents fail to load, and label catalog estimates separately from RSI prices.

- Show the public display name and organization from the RSI Account Dashboard. Refreshing the profile repairs saved account names that used the login email.

- Initialize WBCCU upgrade authentication before resetting the RSI cart. Verify the current cart separately, require confirmed clearing when needed, and stop before adding upgrades if the reset is uncertain.

- Fix a checkout crash caused by an empty WebKit source origin before the first page opens. Keep wallet and checkout-message origin checks in place.

- Confirm offline translation readiness with a fresh, download-disabled engine check. Recheck after returning to the app and release completed download sessions.

- Manage the English-to-Chinese local translation model in Settings. Check availability, request Apple’s download, and retry without switching translation modes.

- Refresh Hangar Log when its page opens. General refreshes and post-action inventory updates keep saved logs without requesting them.
- Choose from eight unlock colors: white, cyan, blue, purple, pink, red, orange and green.
- Open Alipay and WeChat from checkout popups and supported wallet links. Keep the original cart open during payment.
- Restore WBCCU pull-to-refresh for empty, short and failed results.
- Keep WBCCU refreshes independent of gesture-task cancellation. Cancelled requests retain existing deals without a failure alert; real network errors still appear.
- Simplify screen text and repeated hints across sign-in, tools, inventory, and Settings. Keep privacy choices, checkout warnings, and destructive-action confirmations clear.
- In the CCU calculator, exclude or restore all copies of the same ship-to-ship upgrade together. Ship names, search, and shared images follow the selected language.
- Hide inactive app windows and add optional App Lock in Settings. Verification starts automatically on return or restart, with Face ID, Touch ID, or device passcode.
- Choose Arrow, Gladius, F7C Hornet Mk II, Sabre, Vanguard Warden or Esperia Blade for the screen-wide unlock animation. Set the edge, glow and trail color in Settings → Privacy & Security → Unlock Color; white is the default. Dark hulls and clear cutouts remain. Reduce Motion uses a short fade.
- Adjust the unlock animation from 0.3× to 2× under Settings → Privacy & Security, beside App Lock.
- Prepare unlock graphics while locked to reduce work after verification. Use smoother acceleration and deceleration, and remove Arrow's cockpit oval.
- Play queued text translation animations after the ship unlock animation finishes.
- Protect saved account snapshots while the device is locked and exclude them from device backups. Migrate old caches without discarding saved data.
- Limit download sizes, image decoding, SVG rendering, and cache storage to reduce excessive resource use.
- Send email feedback from Settings. Logs and device details start off; selected screenshots and logs can be previewed before sending.
- Refresh warnings and sign-in prompts now reflect only the data being refreshed. Old errors in other sections no longer cause a false warning.
- Keep the support address in private build configuration. Public source and tests contain no real support address.
- Open supported Alipay and WeChat Pay HTTPS pages inside checkout. Payment-app links still open the installed app.
- Check the trusted RSI page, current document, and checkout session before using native credentials or accepting checkout messages.
- Isolate browser cookies and keep authenticated redirects on the original trusted HTTPS origin.
- Redact and limit support reports. Copied diagnostics are local-only and expire after ten minutes.

### 简体中文

- 点开回购物品即可查看 RSI 当前价格与包含的物品，并在详情页开始结账。
- CCU 回购详情显示原始舰船和目标舰船，并在结账前查询所选升级的当前价格。
- 居中显示回购加载提示。即使物品详情加载失败，也保留有效报价，并单独标注目录估算价。

- 显示 RSI 账户主页上的公开显示名称和组织，并在刷新账户时修复误用登录邮箱的名称。

- WBCCU 结账先初始化升级认证，再检查并清空 RSI 购物车；单独确认购物车为空，无法确认时停止添加升级，避免旧商品重复累积。

- 修复结账页面首次打开前因 WebKit 来源为空而闪退的问题，保留支付 App 和结账消息的来源校验。

- 使用禁止下载的翻译会话重新验证离线翻译能力；返回 App 时重新检查，并释放已完成的下载会话。

- 在设置中管理英译中本地翻译模型：检查状态、通过 Apple 下载或重试，无需切换翻译模式。

- 打开机库日志页面时刷新日志；常规刷新及操作后的库存更新保留已有日志，不再额外请求日志。
- 解锁动画可选择白、青、蓝、紫、粉、红、橙、绿八种颜色。
- 结账弹窗和受支持的支付链接可打开支付宝或微信。支付期间保留原购物车页面。
- 修复 WBCCU 页面结果较少、为空或加载失败时的下拉刷新。
- WBCCU 刷新不再受手势任务取消影响；请求取消时保留已有优惠且不再误报失败，真实网络错误仍会显示。
- 精简登录、工具、库存和设置中的重复说明，并保留清晰的隐私选项、结账警告及不可撤销操作确认。
- CCU 计算器会同时排除或恢复起点和终点相同的所有升级副本；舰船名称、搜索及分享图片遵循所选语言。
- 隐藏非活跃的应用窗口，并在设置中提供可选应用锁。返回或重启应用时自动验证，支持面容 ID、触控 ID 或设备密码。
- 解锁动画可选择箭矢、短剑、F7C 大黄蜂 Mk II、军刀、先锋守望者或埃斯佩里亚刀锋。在“设置 → 隐私与安全 → 解锁动画颜色”中调整边缘、光晕和尾迹颜色，默认为白色；舰体保持深色，镂空处保持通透。开启“减弱动态效果”时使用短暂淡入淡出。
- 在“设置 → 隐私与安全”的应用锁选项旁，将解锁动画速度调整为 0.3× 至 2×。
- 锁定时预先准备解锁动画，减少验证完成后的准备工作；使加速和减速更平滑，并移除箭矢剪影的座舱椭圆标记。
- 舰船解锁动画结束后，再播放等待中的文字翻译动画。
- 在设备锁定时保护账户快照，并将其排除在设备备份之外；迁移旧缓存时保留已保存的数据。
- 限制下载大小、图片解码、SVG 渲染和缓存占用，减少过度的资源使用。
- 在设置中发送邮件反馈。日志和设备信息默认不附上；发送前可预览所选截图及日志。
- 刷新警告和重新登录提示仅针对本次刷新的数据；其他页面的历史错误不会再引发误报。
- 通过私有构建配置设置支持邮箱；公开源码和测试不包含真实邮箱地址。
- 在应用内结账时打开受支持的支付宝和微信支付 HTTPS 页面；支付应用链接仍会打开对应应用。
- 使用本机保存的凭据或接受结账消息前，检查 RSI 来源、当前页面及结账会话。
- 隔离浏览器 Cookie；已认证请求仅允许重定向至原受信任 HTTPS 来源。
- 过滤并限制支持报告的内容。复制的诊断仅保留在本机剪贴板，十分钟后过期。

## v1.1.1

### English

- Add Chinese text and available item translations to upgrade selection and confirmation.
- Default Early Access refresh to five workers; Standard stays at two. Custom choices are preserved.
- Restore Gift and Apply Upgrade for eligible pledges after RSI changed its pages and API.
- Simplify the CCU calculator with clearer ship choices, savings, expandable details, and exclusions. Remove Idris-M because it cannot be upgraded.
- Add Early Access referral rewards with current/legacy ladders, pictures, and saved progress. Reached rewards open matching Hangar items; multiple matches get a chooser.
- Show matching saved packages when either profile game-access indicator is tapped.

### 简体中文

- 升级选择和确认页补齐中文文字，并显示已有的物品译名。
- 抢先体验默认使用 5 个刷新任务，标准版仍为 2 个；保留自定义设置。
- 适配 RSI 页面和接口变化，恢复符合条件的物品的赠送及应用升级操作。
- 简化 CCU 计算器，清晰显示舰船选项、节省金额、可展开详情和排除操作；移除无法升级的 Idris-M。
- 新增抢先体验推荐奖励工具，支持新旧阶梯、图片及已保存进度。已达到的奖励可打开匹配的机库物品；多个匹配项可供选择。
- 轻点个人资料中的游戏权限标识，查看匹配的已保存组合包。

## v1.1.0 — Released

### English

- Add more detailed network support logs with sensitive sign-in values filtered out.
- Keep Buy Back quantity badges aligned when names wrap.
- Update Hangar Log from content events instead of polling. Buffer updates during scrolling/search and clear old rows on account changes.
- Use the selected item language in Hangar share pictures. Cloud mode keeps new names in English until reviewed translations are available.
- Improve search, Chinese input, keyboard dismissal, CAPTCHA visibility, and verification-code pasting.
- Show saved Star Citizen and Squadron 42 access on the profile, refreshed through Account or Full Refresh.
- Improve ship matching, including legacy and updated names and the separate Phoenix Emerald entry.
- Preserve saved accounts and cached data when Keychain or snapshot storage fails. Serialize writes and protect against stale account results and uncertain actions.
- Track freshness by section, share validated hosted feeds, preserve unchanged images, and move inventory/search work away from the UI actor.
- Add isolated tests, hosted checks, and opt-in offline performance workloads.

### 简体中文

- 新增更详细的网络支持日志，并过滤敏感登录信息。
- 名称换行时，回购数量标记仍保持对齐。
- 机库日志改为按内容事件更新；滚动或搜索时暂存更新，切换账户时清除旧条目。
- 机库分享图片遵循所选物品语言；云端模式下，新名称保持英文，直到审核后的译文可用。
- 改进搜索、中文输入、收起键盘、验证码图片显示及验证码粘贴。
- 个人资料显示已保存的星际公民和 42 中队权限，通过刷新账户或全部刷新更新。
- 改进新旧舰船名称匹配，并保留独立的凤凰翡翠版条目。
- 钥匙串或快照存储失败时保留账户及缓存；按顺序写入，拒绝旧账户结果，并保护结果不确定的操作。
- 各数据区独立记录刷新时间；共享已验证的数据源，保留未变化图片，并将物品及搜索处理移出 UI 执行器。
- 新增独立测试、自动检查及可选的离线性能测试数据。

## v1.0.10 (Release Candidate)

### English

- Manage trusted devices entirely inside Hangar Express, including verification codes, device lists, and device removal—without opening a browser.
- Character Repair now supports RSI's latest account system, optional reasons and Issue Council links, plus a visible one-hour cooldown after a successful request.
- One Language setting now controls the app and item names across Hangar, Fleet, and Buy Back. Cloud or Local translation preference is preserved across updates, and Buy Back text is included in Cloud translation review without uploading personal account information.
- Typing, Chinese input, keyboard presentation, and search are smoother, with a convenient button for dismissing the keyboard.
- Account Tools have a cleaner layout. Trusted Devices and Character Repair are available to everyone, while WBCCU Deals is clearly marked and remains exclusive to Early Access.
- Restored online catalogue and translation data, aligned ship roles between Fleet cards and ship details, and improved WBCCU empty-state messaging.

### 简体中文

- 现在可完全在机库通内管理受信任设备，包括输入验证码、查看设备列表和移除设备，无需打开浏览器。
- 角色修复现已适配 RSI 最新的账户系统，修复原因可留空，也可填写 Issue Council 链接；成功提交后会显示一小时冷却时间。
- 现在只需一个“语言”设置，即可同时控制应用界面以及机库、舰队和回购中的物品名称。更新应用后会保留云端或本地翻译方式；回购文本也会加入云端翻译审核，且不会上传个人账户信息。
- 优化了英文与中文输入、键盘弹出和搜索时的流畅度，并新增便捷的收起键盘按钮。
- 账户工具区域采用更简洁的布局。受信任设备和角色修复向所有用户开放，WBCCU 优惠带有清晰标识并继续仅限抢先体验用户使用。
- 恢复了在线舰船目录和翻译数据，统一了舰队卡片与舰船详情中的舰船定位，并改进了 WBCCU 空状态提示。

## v1.0.9 (In Progress)

### Added
- Added a Beta badge and one-time experimental-feature disclaimer before opening WBCCU Deals for the first time.
- Added an Apple Intelligence-inspired left-to-right reveal when Hangar item text changes from English to a translated language, including a subtle multicolor luminous edge and Reduce Motion support.
- Added a translation-method chooser when selecting a translated Hangar item language and after upgrading, with clear Local and Cloud explanations, the current choice preserved, and a reminder that the method can be changed later in Settings.
- Added a WBCCU Deals tool that displays current StarCitizen-Info Warbond upgrade offers with ship artwork, standard and Warbond values, savings, and feed freshness.
- Added an Event Calendar tool with official CIG and Bar Citizen dates from StarCitizen-Info, agenda and location filters, in-app event sources, sharing, Calendar export, and an offline last-known-good feed.
- Added clearly labeled anticipated dates for nine major annual Star Citizen events, projected from their official 2025 month/day windows.

### Changed
- Opens the item-translation method chooser at full height so every explanation is immediately visible, with Cloud presented first as the blue primary choice and Local shown as a neutral grey alternative.
- Caches the Account profile-background choices locally and reuses them until the fleet inventory changes, avoiding repeated full-fleet grouping and sorting when Account is opened.
- Silently refreshes the hosted Hangar item translation dictionary whenever the app launches or returns to the foreground while a translated item language is selected; English skips the refresh entirely.
- Started the `1.0.9` release branch and release-note tracking for ongoing work.
- Set the app release metadata to version 1.0.9, build 45.
- Began the Early Access overhaul with a compact Settings status row and moved the profile badge preference into Manage Plans, while preserving existing StoreKit product IDs and saved entitlement keys so current access carries forward after updating.
- Removed duplicate lifetime-plan details from the Early Access status card so lifetime owners see one concise Lifetime Access line.
- Kept Manage Plans card fills and borders visible when expanding the sheet to full height.
- Shortened the Early Access notice by removing its redundant affiliation footer.
- Simplified the Early Access feature comparison labels and values for faster scanning.
- Reworded Manage Plans headings, restore controls, guidance, and StoreKit status messages to avoid purchase terminology.
- Clarified that Early Access support funds Hangar Express only, does not buy anything from CIG or RSI, and does not guarantee specific or continued app features.
- Reframed the Early Access status message around Hangar Express being free and supporter contributions being optional.
- Updated the in-app legal wording and removed the Official RSI Website link. Usage rights are defined in [PERMISSIONS.md](PERMISSIONS.md).
- Replaced the broken WBCCU store link with an in-app cart that clears the RSI cart through its authenticated cart mutation, verifies it is empty, prepares only the selected source-to-Warbond upgrades, and opens checkout inside Hangar Express.
- Simplified WBCCU deal cards by removing redundant availability and new-money labels and shortening the cart status text.
- Simplified the WBCCU footer to show only the feed's last-updated time above the cart controls.
- Hid WBCCU checkout controls for an empty cart and made them float at the bottom of the screen while the cart contains upgrades.
- Added a compact red Clear Cart action to the floating WBCCU checkout controls.
- Reorganized Tools into a compact two-column grid with icon tiles and concise titles.
- Added persistent drag reordering to the Tools grid after a deliberate one-second hold.
- Renamed the Tools grid entries with shorter, clearer English and Simplified Chinese labels.
- Moved cloud terminology generation into a durable background queue and made the app upload up to four batches in parallel, so catalog-term submissions finish quickly on the phone while generation and retry work continue in the cloud.
- Simplified the Cloud Review privacy message to clearly state that only text needing translation is uploaded and that uploads contain no personally identifiable information.
- Reduced Cloud Review upload latency by batching validated text for background processing and hiding the upload progress bar as soon as queueing completes.

### Fixed
- Unified RSI browser authentication for buy-back checkout, WBCCU checkout, device management, account actions, and visible checkout pages so HttpOnly launcher tokens are supplied consistently to navigation and scripted requests.
- Dismissed the refresh progress overlay one second after its final 100% completion update, instead of leaving a completed card visible while background refresh work finishes.
- Fixed valid RSI organizations appearing unavailable when launcher authentication omitted the username by resolving the citizen handle from the authenticated account menu, saving that identity for later refreshes, and retaining the last successfully loaded organization during temporary lookup failures.
- Fixed intermittent signed-out WBCCU checkout pages by carrying the freshly prepared RSI session into the in-app browser, verifying WebKit retained its cookies, and attaching them to the first cart request.
- Moved on-device translation cache encoding and atomic file writes off the main thread, coalesced intermediate saves, and added ordered completion and background flushes so large hangars stay responsive without changing existing cache data.
- Fixed tool reordering so the selected icon follows the drag while surrounding icons animate into place, instead of lifting the entire Tools section.
- Fixed the dragged tool remaining enlarged after release and removed animation lag from finger tracking. Tool tiles now grow throughout the full one-second hold, provide a haptic cue when reordering activates, use a scroll-cooperative recognizer before activation, and disable page scrolling while an icon is being dragged.
- Fixed Logged-In Device Management for valid RSI sessions whose authentication cookies are HttpOnly by supplying the native session tokens to device requests, while treating RSI's HTTP 200 `ErrNotAuthenticated` response as an expired session that requires sign-in.

## v1.0.8 (In Progress)

### Added
- Added the ability to request an RSI character repair from Hangar Express when an account is eligible.
- Added left-swipe CCU exclusions to the calculator, with immediate path recalculation and an option to restore excluded upgrades.
- Added image export actions to save or share complete CCU calculations, plus a direct Save to Photos action for Hangar share pictures.

### Changed
- Made ship selection feel smoother in the CCU calculator.
- Simplified the CCU calculator summary to clearly show destination MSRP, melt value, total savings, and the payment breakdown.
- Renamed the untranslated Item Language option from Original to English.
- Standardized displayed dates as MM/DD/YYYY in English and YYYY/MM/DD in Simplified Chinese.
- Made Hangar and Fleet images appear sooner while scrolling quickly.
- Changed Hangar Log so it opens right away and starts showing entries in groups of 10 as they load.

### Fixed
- Fixed CCU calculator totals so the source ship is valued at its owned melt value, or MSRP when it is not owned, and added a value choice when owned copies have different melt values.
- Fixed Early Access renewal and auto-renewal details getting stuck on Checking until Manage Plans was opened.
- Fixed Hangar Log refreshes that could look empty or frozen while entries were still loading.
- Reduced app slowdown during Hangar Log refreshes.

## v0.5 (In Progress)

### Changed
- Moved active development onto the `v0.5` branch for the next round of account-page polish.
- Removed the account profile card's top-right organization and email icons for a cleaner presentation.
- Updated the account profile card to use the highest-MSRP owned ship with a known value as a cropped background image.
- Added a profile-card background picker so each account can save any owned ship as its preferred card background, with an automatic highest-MSRP fallback.

### Fixed
- Stopped Fleet from silently dropping unmatched ship entries when the hosted catalog cannot identify an exact ship variant, which restores missing capitals like some Idris pledges.
- Improved legacy fleet ship matching so older RSI names like `Idris-M Frigate`, `Idris-P Frigate`, `Mk1`, and older Hornet variants that omit `Super` now resolve to hosted MSRP, thumbnails, and full manufacturer names when the catalog has them.
- Changed `Clear Local Cache` to warn that a full reload is required, then clear cached snapshots and images before immediately rebuilding the live account data.
- Changed expired or missing RSI session cookies to trigger a dedicated re-login flow instead of a generic refresh failure, while keeping cached data visible when possible.

## v0.4 (In Progress)

### Added
- Added a stronger unofficial-app warning to the login screen so users see that Hangar Express is not an official RSI app before signing in.

### Changed
- Replaced the custom repository license file with an all-rights-reserved setup plus a separate limited personal-use permissions notice.
- Clarified the legal copy to state that Star Citizen, Squadron 42, RSI, and related game content shown by the app belong to the Cloud Imperium group of companies and their respective owners.

## v0.3 (In Progress)

### Added
- Added RSI store credit to the account snapshot when the live session exposes a logged-in account balance.
- Added a legal settings section plus repository disclaimer and custom personal-use license documents.

### Fixed
- Changed the account snapshot so the main value now shows current value and the smaller sublabel shows melt value.
- Tightened the account snapshot into a denser two-column layout so the extra summary cards fit more cleanly.
- Stopped live current-value totals from always mirroring melt by using the hosted ship MSRP feed for ship and CCU-based packages when available.
- Improved live store-credit retrieval by opening the top-right account avatar panel and reading the Store Credit row directly.
- Moved ship MSRP and CCU actual-value enrichment off the in-app RSI storefront flow and onto the hosted `ships.json` catalog.
- Persisted the last synced hangar snapshot on disk so normal build-to-build app updates can reopen cached data without forcing an immediate live reload.
- Fixed Fleet so unmatched FPS equipment no longer shows up under `Unknown`, and `GREY` catalog items now group under `Grey's Market`.
- Grouped duplicate ships in Fleet into counted rows so identical ships do not render multiple separate entries.
- Changed grouped hangar and fleet rows to show per-item values instead of reading like combined totals.
- Removed the always-zero recovered-value line from Buy Back rows to keep that list cleaner.
- Switched store-credit retrieval away from brittle avatar-popover scraping to RSI's structured `accountDashboard` credits data, with the side panel kept as a fallback path.
- Fixed store-credit normalization so RSI's structured balance now treats the last two digits as cents instead of whole dollars.

## v0.2 (In Progress)

### Added
- Started the `v0.2` release branch and patch notes tracking for ongoing work.
- Added a new `Account` tab to hold account-specific summary information.
- Added multi-account session storage so multiple RSI logins, cookies, and saved credentials persist in Keychain at the same time.
- Added an account switcher in `Settings` with one-tap switching plus an `Add Another Account` flow.
- Added saved-account buttons on the login screen so stored RSI sessions can be reopened without typing credentials again.
- Added a searchable buy-back list with search-activated quick filters for skins, ships, packages, and upgrades.

### Fixed
- Updated the RSI verification code field to accept letters and numbers instead of a numbers-only keyboard.
- Normalized verification codes to uppercase alphanumeric characters while typing so RSI email codes paste cleanly.
- Moved the hangar snapshot summary out of the `Hangar` tab and into the new `Account` tab.
- Moved `Settings` behind an account-screen toolbar button instead of keeping it as a standalone tab.
- Added common hangar search filters for `LTI`, `Upgrades`, and multi-ship `Packages`.
- Migrated older single-account saved sessions forward automatically so existing users keep their current cookies after upgrading.
- Hid the hangar’s common search filters until the search bar is active so the list stays cleaner when not searching.
- Fixed live hangar refresh so short pledge pages no longer get treated as the last page before the full hangar is synced.
- Raised the live RSI pagination safety limits and stopped silently truncating very large hangars mid-refresh.
- Grouped exact duplicate hangar items into counted rows while still keeping near-matches, like giftable versus locked copies, separated.
- Fixed missing hangar thumbnails for flair and other single-item pledges by using RSI’s pledge-card thumbnail instead of only item-detail images.
