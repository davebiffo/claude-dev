---
name: jira-commit
description: Use this skill whenever you are about to create, amend, or draft a git commit message in ANY repository — git commit, "commit this", "commit these changes", squashing/rebasing, or writing a commit message for a PR. Every commit message must start with a JIRA ticket ID followed by " : " then the message, e.g. "SCM-123456 : Fix null pointer in auth handler". Triggers on: git commit, commit message, amend, rebase -i, squash.
---

# JIRA-prefixed commit messages

All commit messages in this user's repositories must follow this format on the summary line:

```
<TICKET-ID> : <message>
```

Example: `SCM-123456 : Fix null pointer in auth handler`

- Exactly one space, colon, one space (` : `) between the ticket and the message — not a hyphen, not a bare colon.
- The ticket pattern is JIRA-standard: one or more uppercase letters, a hyphen, then digits — e.g. `SCM-123456`, `ATLAS-42`, `SAGE-7`.
- For a multi-line commit message, the prefix goes on the summary line only:
  ```
  SCM-123456 : Short summary

  Longer body text here, no ticket prefix repeated.
  ```

## Determining the ticket

1. **First, check the current branch name** for a ticket pattern (`git rev-parse --abbrev-ref HEAD`). Common conventions this covers: `SCM-123456-description`, `feature/SCM-123456-description`, `bugfix/ATLAS-42`. Use a regex like `[A-Z][A-Z0-9]+-[0-9]+` to extract it.
2. If a ticket is found in the branch name, use it automatically — don't ask the user to confirm.
3. **If no ticket can be found in the branch name, stop and ask the user** for the JIRA ticket before running `git commit`. Never guess, invent, reuse an unrelated ticket, or fall back to a placeholder like "NOJIRA" — always prompt instead.
4. If the user supplies a commit message without a ticket prefix themselves, prepend the detected (or asked-for) ticket rather than passing the message through unmodified.

## Applying it

```bash
git commit -m "SCM-123456 : Fix null pointer in auth handler"
```

When amending or rebasing, preserve the existing ticket prefix on each commit being rewritten unless the user explicitly asks to change it — never strip it.
