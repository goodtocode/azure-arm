# Agent Instructions

- Never assume Node.js or Python is installed. Do not require either for routine agent commands, scripts, tests, or validation; use existing supported tooling instead.
- Prefer PowerShell for scripting and automation, and C# for enterprise application code.
- Use an existing Node.js or Python dependency only when the task actually requires it and its availability has been verified; do not install either merely for agent convenience.
- Follow the repository-specific guidance in `.github/copilot-instructions.md`.
