---
title: Share to Hugging Face
description: Review selected conversations and approve a one-time upload to a private dataset in your own Hugging Face account.
---

# Share to Hugging Face

You can turn finished conversations into a dataset for a later [training job](train.md). This is optional. Ordinary chat and [Bluetooth hosting](mesh.md) work without a Hugging Face account.

## Review an upload

1. In **History**, choose **Select**, pick the conversations you want and tap **Share to Hugging Face**. You can also press and hold a single conversation.
2. Check which conversations have a finished answer. **Preview** shows part of the first record. Review the original chats too.
3. Pictures and tool results are removed by default. Detected URLs are replaced. Tool names and arguments, transcripts, other text and video details can still contain personal information.
4. Tap **Continue**. If needed, verify a Hugging Face token with write access. This checks your account and lists private datasets. It sends no conversation content.
5. Choose a private dataset in your account or enter a new name. **Review upload** shows the recipient, repository and what you chose to include. Tap **Review all selected data** to inspect each record and any pictures before you decide.
6. **Allow upload** authorizes this upload to Hugging Face, Inc. **Go back** returns to the dataset choice. **Cancel** closes the sheet without sending your chats.

loopl checks the dataset’s owner and visibility again before committing. If a name is already in use, choose an existing private dataset or use a different name.

## What an upload contains

Each upload adds a JSONL file and updates the dataset’s README. If you keep pictures, the app also uploads the image files.

| Included data | Purpose |
|---|---|
| User messages, model answers, fixed training prompt, tool definitions and calls | Reconstruct each finished conversation for training |
| Optional images and tool results | Include visual examples and tool output when you choose to keep them |
| Video filename, duration, frame details and transcripts when present | Describe video inputs without uploading the original video file |
| A hashed conversation ID, model and app version, platform, timestamp and redaction choices | Identify the record and how it was prepared |

Approving an upload does not start training. Manage or delete remote copies from your Hugging Face account. **Settings → Hugging Face → Remove token** signs the app out. See [Privacy](../privacy.md) or [contact support](../support.md).
