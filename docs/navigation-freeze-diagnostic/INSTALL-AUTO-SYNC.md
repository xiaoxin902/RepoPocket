# 在 Fork 安装导航冻结诊断自动同步

1. 在 `xiaoxin902/RepoPocket` 的默认 `main` 打开 Codespaces。确保 `main` 与 `origin/main` 一致，工作树干净，且已用有权更新 Actions 工作流文件的账号登录 GitHub。
2. 打开附件 `install-auto-sync.sh`，**从第一行到最后一行一次性复制到 Bash 终端**。不要先保存到 Fork 工作树，否则干净检查会拒绝。脚本仅含 ASCII；会检查 origin 的读取和推送地址、分支、远端 HEAD 与工作树，解包四个文件并给现有 Build IPA 登记两个测试。测试通过才提交并普通推送 Fork 的 `main`。若推送被保护规则拒绝，本地提交会保留；不要强推。
3. 在 [Actions](https://github.com/xiaoxin902/RepoPocket/actions) 确认 Fork 已启用工作流，从 **Sync navigation freeze diagnostic** 选择 `main` 手动运行一次。也会每天北京时间 11:23（UTC 03:23）定时检查；实际起跑时间由 GitHub 决定。

## 自动运行的边界

- 只检查 `wm0104/RepoPocket` 最新稳定 Release。用实际抓取的 tag 解引用到提交 SHA，不把 `target_commitish` 当 SHA。摘要记录 tag 与 SHA。不会追补所有错过的旧版本。
- 诊断分支为 `diagnostic/navigation-freeze-vX.Y.Z`。若已存在，不更新、不重新触发构建。新分支只改应用与其对应测试共两个文件；结构不符则失败，三处目标均消失且旧标识符不再出现则以退出码 20 报告「上游可能已修复」，不创建分支。
- `contents: write` 用于创建分支，`actions: write` 用于触发现有 `build.yml`。无需配置 PAT。上游静态测试在无网络、只读、无仓库凭据的容器里执行。
- **只有已核对的 1.2.9 提交 `5978d58275fe589326ebee517619963919b95f59` 会自动触发 Build IPA。** 该提交的 build 只有读取权限，发布 job 限定在上游仓库的 `main` / `test`，不满足 Fork 诊断分支条件。未来提交仍会自动移植和推送；构建留待审核，确认其 workflow、发布条件及调用的脚本后再手动构建，不要向构建提供不必要的密钥。
- 若推送被 GitHub 拒绝，检查诊断分支规则，以及 token 是否被限制引入上游不同版本的 `.github/workflows/*`。不会绕过限制。若分支已推送但 dispatch 失败，任务标红且分支保留：到 [Build IPA](https://github.com/xiaoxin902/RepoPocket/actions/workflows/build.yml) 手动选择对应诊断分支，布尔输入均关闭、标题留空。重跑同步不会替你重试已有分支。
- 不改版本或标识符，不发布 Release、tag 或 PR。Build IPA 接受触发不代表编译通过；安装产物后需单独复测 Issue / Actions / Release / Code、目录时间显示和点击停用。用户在 1.2.8 的真机验证不自动覆盖新版本。
