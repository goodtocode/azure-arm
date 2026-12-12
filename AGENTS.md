# Agent Instructions

- Never assume Node.js or Python is installed. Do not require either for routine agent commands, scripts, tests, or validation; use existing supported tooling instead.
- Prefer PowerShell for scripting and automation, and C# for enterprise application code.
- Use an existing Node.js or Python dependency only when the task actually requires it and its availability has been verified; do not install either merely for agent convenience.
- Prefer built-in file, search, and edit tools and narrow, read-only operations; limit searches and reads to the relevant files and output.
- For shell commands, use simple, clearly scoped operations and repository-relative paths when the working directory is known and the tool permits them. Preserve the actual target and use absolute paths when required.
- Separate inspection from changes; run the smallest relevant validation first. Avoid unnecessary broad scans, chained commands, installs, and scripts with side effects.
- Never disguise an action, change its target, bypass a security control, or skip necessary validation to avoid approval. Request required approval for consequential or destructive operations.
- Follow the repository-specific guidance in `.github/copilot-instructions.md`.
