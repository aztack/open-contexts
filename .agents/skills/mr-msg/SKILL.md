---
name: mr-msg
description: Summarize commit logs for a Merge Request. When you need to generate a concise Markdown summary of changes between two git references (usually from the last merge to HEAD) in a specific language.
tags:
  - dev
  - git
---

# mr-msg

This skill helps you generate a professional Merge Request (MR) summary by analyzing git commit logs.

## Usage

When asked to generate an MR summary or summarize recent changes:

1.  **Extract Parameters**:
    *   `to`: The target git reference (default: output of `git rev-list HEAD --merges -1`).
    *   `from`: The source git reference (default: `HEAD`).
    *   `lang`: The language for the summary (default: `English`).

2.  **Fetch Commits**:
    Execute the script [`.agents/skills/mr-msg/scripts/get_commits.sh`](.agents/skills/mr-msg/scripts/get_commits.sh) with the extracted `to` and `from` parameters.

3.  **Summarize**:
    *   Analyze the fetched commit messages.
    *   Group changes by logic (e.g., Features, Bug Fixes, Refactoring).
    *   Generate a Markdown summary in the specified `lang`.
    *   **Craft a single, descriptive sentence for the main title that summarizes the entire change.**
    *   Use appropriate emojis in the section headers.

## Output Format

```markdown
# 🚀 [A one-sentence summary of the entire MR]

## 📝 Description
[General overview of the changes]

## 🛠️ Changes
- **Category**: [Description of changes]
- **Category**: [Description of changes]

## 🧪 Verification
[Mention if any tests were added or run]
```

## Anti-Patterns

- **DO NOT** just list every commit message as a bullet point.
- **DO NOT** include technical hashes or author names in the final summary unless specifically requested.
- **DO NOT** use generic titles like "Commit Summary".
