# cai-dat-openclaw-windows-mac-linux-emtroly

Cài đặt OpenClaw trên Windows, macOS và Linux với gateway local, Token Codex mặc định tại `https://codex.anhlaptrinh.vn/v1`, model `gpt-6.2-sol` khi người dùng cung cấp API key, chỉ dùng ba model `gpt-6.2-sol`, `GPT-6.1-terra`, `gpt-6.3-astra`; không tự bật DeepSeek.

Phiên bản cài đặt mặc định là **phiên bản OpenClaw stable cao nhất hiện nay** trên npm (`openclaw@latest`, được installer tự động phân giải thành số phiên bản cụ thể trước khi cài — tại thời điểm cập nhật là `2026.12.24`), hoặc có thể ghim bản cụ thể qua `OPENCLAW_VERSION` / `-OpenClawVersion`. Nếu máy chưa có OpenClaw hoặc đang ở bản thấp hơn bản stable cao nhất, installer tự cài mới/nâng cấp; nếu đã đạt hoặc cao hơn bản đích (khi dùng `latest`), installer giữ nguyên không hạ bản. Installer tự tra cứu `engines.node` từ npm (ví dụ `>=24.16.0 <25 || >=26.1.0` cho `2026.12.24`), từ chối Node không tương thích và kiểm tra `openclaw --version` trước khi cấu hình Gateway.
