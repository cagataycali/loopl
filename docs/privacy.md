---
title: "Privacy"
description: "How loopl handles local chat, Bluetooth programs, device tools, optional Hugging Face downloads, uploads and training."
hide:
  - navigation
---

# Privacy policy

*Updated December 19, 2026 · loopl for iPhone and iPad · Çağatay Çalı*

**Ordinary chat runs on your device.** loopl does not send prompts or attachments to a third-party AI service for ordinary chat. You can use a downloaded model without an account or internet. There is no loopl chat server, advertising, tracking or in-app analytics. The developer does not receive your conversations, model files or access token.

You can choose to share information through specific features. You can decline any of them and keep using local chat.

**Version information.** The controls below apply to loopl 1.0 from build 44. Earlier betas have fewer confirmation steps. For example, they can send web searches without asking each time when the web tool is enabled. If you use an earlier beta, keep the web tool disabled and avoid sharing sensitive content.

## On your device

**Chat and tools.** Text you type, attachments you choose or capture, answers and tool results are processed locally and can be saved in History so you can return to them. This may include photos, recordings, transcripts and video details. The app stores preferences, custom instructions and notes you ask the model to remember. Downloaded model files are stored on your device or a drive you select. The app excludes its internal model directory from device backups. Other local data may be included in your device backups according to your settings.

**Device access.** Depending on the tools you use, loopl can use clipboard contents, media information, battery and storage status, contacts, photos, calendars, reminders and location to answer your request or carry out an action. Camera and microphone access lets you attach photos, video or sound. iOS asks for access to protected resources. When available, Apple’s on-device model, image, speech and translation features run locally. Apple may need to download language or model assets. Items you choose to save in other apps may sync according to their settings.

**Controls.** Delete conversations in **History** and models in **Models**. Remembered notes are separate. Clear them in **Settings → Privacy & sharing**. Reset instructions under **Settings → System prompt**. Revoke permissions in iOS Settings. Removing a local copy does not remove backups, files on an external drive, or copies saved by someone else.

## Bluetooth programs

[Share on Mesh](app/mesh.md) is off until you choose **Start Bluetooth**. Devices in range and relays can see a temporary name and ID and, after approval, a program listing with capabilities. The host sees the connecting device’s name and ID. Compare the full ID and approve only a device you know. You can decline the invitation.

On versions with **Scan guest code**, you can use the camera to check the guest’s ID. The scan is optional. loopl compares the code on your device, without saving the camera image or sending it to a model or service. A match does not grant access. You still decide whether to approve the guest.

The approved guest sends questions, optional notes and, for compatible models, small photos. The host processes them locally and returns generated answers. Mesh encrypts this content between the endpoints. Relays carry traffic and may observe routing information. Guests do not get access to the host’s conversations, tools, saved notes or accounts. Guest requests are kept out of loopl History. A note is replaced by a new note or used with the next question. Stopping the session clears session state. A guest may keep received answers on their own device.

Training can affect what a model says. Even though the guest can’t open your chats, a model trained on personal conversations may repeat details from them. Choose a public model if your training data is private.

Tap **Stop sharing** or leave the app to withdraw access. Sessions expire after ten idle minutes or one hour. The single-device demo uses an in-memory connection and does not use the Bluetooth radio.

## Hugging Face

[Hugging Face, Inc.](https://huggingface.co/privacy) is an optional third-party model hosting and AI training service. These are separate choices.

| When you choose | What is sent and why |
|---|---|
| Browse, search, refresh or download models | Hugging Face receives catalog requests, submitted search terms, requested model names, revisions and file paths to list, check, repair or download models. Hugging Face and its delivery providers receive connection information such as your IP address. These requests exclude your conversations. |
| Verify a token or sign in | Hugging Face receives the token to verify your account and authorize subsequent requests. loopl saves it in Keychain and caches account details locally to show your name, access scopes and private repositories. A public model can be downloaded without signing in. |
| **History → Share to Hugging Face → Review upload → Allow upload** | Only after approval, loopl sends the selected finished conversations to a private dataset in your account. This can include messages, answers, tool definitions and arguments, transcripts, video filenames and details, a hashed thread ID, export time, platform, app and model information. Pictures and tool results are removed by default, and detected URLs are replaced. You can change these choices. Review carefully because other text can still contain personal information. |
| **Models → Train your own** | With separate approval, Hugging Face Jobs uses the selected private dataset, including any pictures and tool data it contains, to train a model under your account. The service receives the script, settings and a token as a job secret. It processes job logs, stores results in your account and bills you for compute. Uploading a chat alone does not start training. |

**Training reports.** To show how a model performs, the job may save excerpts of questions, expected answers and generated replies in evaluation reports alongside the private model files on Hugging Face. Keep these repositories private if they contain sensitive material. [Learn about training](app/train.md).

**Control your copies.** Cancel before approval to keep chats local. Use **Settings → Hugging Face → Remove token** and revoke tokens in your [account settings](https://huggingface.co/settings/tokens). Stop a running job from its progress screen. Remove datasets, model repositories and other stored copies in your Hugging Face account. Removing a token or deleting a local chat does not cancel an existing job or erase uploaded content. Hugging Face applies its [privacy policy](https://huggingface.co/privacy) to account records, logs, retention and deletion requests.

## Websites, Apple and other recipients

- Each web tool request asks you to review its destination and data before sending it. The named website receives the approved URL, parameters, headers and any request body, as well as connection details. An app link can pass text and parameters to the named app or its displayed fallback. These recipients can include AI services if you choose one. Deny a request to keep that information in loopl.
- A chat card waits for your approval before loading a web picture or map, even when you return to a saved conversation. Review the address before opening a chat link or loading a picture. The named site or its app can receive the full address, including any conversation details in it, and your IP address.
- With permission, the location tool can send rounded coordinates to Apple to look up a place name. Selecting exact location for local tools does not increase the precision of that lookup. If you approve a map preview, Apple Maps can receive the map area and your IP address. Opening it in Maps can also share pin names and coordinates with Apple. See [Apple’s privacy policy](https://www.apple.com/legal/privacy/).
- If you enable the recent photos tool and give it access, Apple Photos may download the original pictures from your iCloud account. In Offline mode the tool requests only pictures already on the device. A guest on Mesh cannot use this tool.
- If you use the system share sheet, the recipient you choose receives the export. Check for sensitive text, images or tool results first.
- **Offline mode** blocks loopl’s web tool, web pictures, map previews, web links in the conversation, online place lookups and Hugging Face access. It still permits local Bluetooth sharing. It cannot disable networking in other apps or system services.

## Protection, retention and contact

We require any provider processing personal information on our behalf to give it the same or equivalent protection described here, including limited use, restricted access and protection during transfer. loopl uses HTTPS for online service requests, Keychain for the token and private dataset checks for approved chat uploads. Services you use through your own account, apps and websites you select, and people you share with control the copies they receive. Check their terms and share only material you have permission to share.

If you email support, the developer receives your email address, message and any attachments through Google’s Gmail service. These are used to respond to your request and kept only as needed for support and applicable recordkeeping. Please avoid sending chat contents, tokens or personal files. For access, correction or deletion requests, email <!--email_off-->[cagatay.developer@gmail.com](mailto:cagatay.developer@gmail.com?subject=loopl%20privacy)<!--/email_off--> or visit [Support](support.md).

This policy covers the loopl app. Other apps built with the open-source SDK have their own operators and policies. Updates to this page are dated above.
