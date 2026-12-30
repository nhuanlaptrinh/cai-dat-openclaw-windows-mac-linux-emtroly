# cai-dat-openclaw-windows-mac-linux-emtroly

Cài đặt OpenClaw phiên bản stable cao nhất trên Windows, macOS và Linux với gateway local chạy ngầm, Token Codex mặc định tại `https://codex.anhlaptrinh.vn/v1` (chỉ dùng ba model `gpt-6.2-sol`, `GPT-6.1-terra`, `gpt-6.3-astra`, mặc định `gpt-6.2-sol`; không tự bật DeepSeek) và **tích hợp mặc định quy trình cấp Full Quyền Owner Telegram + Zalo** (`cap-full-quyen-owner-telegram-zalo-openclaw`).

Phiên bản cài đặt mặc định là **phiên bản OpenClaw stable cao nhất hiện nay** trên npm (`openclaw@latest`, được installer tự động phân giải thành số phiên bản cụ thể trước khi cài — tại thời điểm cập nhật là `2026.12.24`), hoặc có thể ghim bản cụ thể qua `OPENCLAW_VERSION` / `-OpenClawVersion`. Nếu máy chưa có OpenClaw hoặc đang ở bản thấp hơn bản stable cao nhất, installer tự cài mới/nâng cấp; nếu đã đạt hoặc cao hơn bản đích (khi dùng `latest`), installer giữ nguyên không hạ bản. Installer tự tra cứu `engines.node` từ npm (ví dụ `>=24.16.0 <25 || >=26.1.0` cho `2026.12.24`), từ chối Node không tương thích và kiểm tra `openclaw --version` trước khi cấu hình Gateway.

## Tích hợp mặc định cấp Full Quyền Owner (Telegram + Zalo)

Mặc định sau khi cài đặt/cấu hình OpenClaw, cả 3 installer đều tự chạy `scripts/configure_owner_full_access.js` (có backup, kiểm tra schema `openclaw config validate` trước khi ghi và kiểm tra lại bằng `--check` sau khi khởi động Gateway):

- **Full Exec cho agent `main`**: `tools.profile=full`, `tools.exec={host:"gateway", mode:"full", strictInlineEval:false}`, `tools.fs.workspaceOnly=false`, `tools.elevated.enabled=true`, và đồng bộ native exec approvals (`security=full`, `ask=off`, `askFallback=full`, `autoAllowSkills=true`).
- **Quyền Owner exact qua Telegram / Zalo**: khi cung cấp `TELEGRAM_BOT_TOKEN` và/hoặc `TELEGRAM_OWNER_ID` (`TELEGRAM_OWNER_IDS`), `ZALO_OWNER_ID` (`ZALO_OWNER_IDS`), script tự bật kênh, gắn binding về `main`, thêm ID số chính xác vào `allowFrom`, `commands.ownerAllowFrom`, `tools.elevated.allowFrom`, `execApprovals.approvers`, `approvals.exec.targets`, `approvals.plugin.targets` và `toolsBySender` (giữ nguyên danh sách `deny` chặn tool nhạy cảm cho mọi sender không phải owner `*`). Không bao giờ mở wildcard owner hoặc tự mở group ngoài policy hiện hữu (chỉ mở Zalo group nếu truyền rõ `--open-zalo-groups` / `OPEN_ZALO_GROUPS=1`).
- **Skill Workshop duyệt từng proposal**: đặt chế độ đề xuất/chờ duyệt (`plugins.entries["skill-workshop"].config.autonomous.mode="propose"` trên `2026.12+` hoặc `skills.workshop.approvalPolicy="pending"` trên bản cũ), không tự động áp dụng (`auto`).
- **Owner Training Policy**: tự đồng bộ khối quản lý `Verified owner training` vào `AGENTS.md` của workspace `main` (chỉ lưu summary an toàn, từ chối lưu mật khẩu/token/secret hoặc raw transcript).
- **Thông báo Telegram mặc định sau khi hoàn tất**: ngay sau khi restart Gateway và `--check` đạt chuẩn, installer tự gọi `--notify` gửi tin nhắn Telegram tới ID chủ sở hữu (gồm phiên bản OpenClaw, máy cài, Dashboard, model mặc định và xác nhận đã cấp quyền Owner; tuyệt đối không chứa API key hay token). Có thể tắt bằng `-SkipTelegramNotify` hoặc `SKIP_TELEGRAM_NOTIFY=1`.

Các biến môi trường đầu vào (tuyệt đối không lưu key/token thật trong repo):

- `TOKEN_CODEX_API_KEY` (hoặc `CUSTOM_PROVIDER_API_KEY`)
- `TELEGRAM_BOT_TOKEN`
- `TELEGRAM_OWNER_ID` / `TELEGRAM_OWNER_IDS` (ID số Telegram đã xác minh, có thể nhiều ID cách nhau bởi dấu phẩy)
- `ZALO_OWNER_ID` / `ZALO_OWNER_IDS` (ID số Zalo Personal đã xác minh, tùy chọn)
- `OPENCLAW_VERSION` (mặc định `latest`)
- `SKIP_OWNER_ACCESS=1` / `-SkipOwnerAccess` (chỉ dùng nếu cố ý bỏ qua bước cấp quyền)
- `SKIP_TELEGRAM_NOTIFY=1` / `-SkipTelegramNotify` (chỉ dùng nếu muốn tắt tin nhắn Telegram báo hoàn tất)
