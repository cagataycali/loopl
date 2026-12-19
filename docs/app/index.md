---
title: "App"
description: "The free loopl iPhone app — the SDK's showcase. Pick a public model and talk to an agent that uses the phone. No account needed for local chat."
hide:
  - navigation
---

# The app

Free, no sign-in, no analytics. On first launch you pick a model (loopl 0.8B · 2B · 4B, or Apple Intelligence with no download) and it downloads once; from then on you talk to an agent that uses the phone — with the network off if you like.

<div class="l-actions l-actions--page"><a class="l-btn l-btn--ink l-btn--tf" href="https://testflight.apple.com/join/uUNjfzW9">Get it on TestFlight</a><a class="l-link" href="https://github.com/cagataycali/loopl">Build from source</a></div>
<p class="l-micro">Public beta · iOS 18+ · the App Store listing follows the 1.0 review.</p>

<div class="l-shots l-shots--v2">
<figure class="l-shot"><div class="l-phone l-phone--mini" aria-hidden="true"><div class="l-phone__screen"><picture><source srcset="../assets/app2/offline-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/offline-dark.png" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/offline-light.webp" type="image/webp"><img src="../assets/app2/offline-light.png" alt="The chat screen in airplane mode: the model is ready, everything runs on this device" width="393" height="852" loading="lazy" decoding="async"></picture></div></div><figcaption>Ready, offline, on this device.</figcaption></figure>
<figure class="l-shot"><div class="l-phone l-phone--mini" aria-hidden="true"><div class="l-phone__screen"><picture><source srcset="../assets/app2/tool-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/tool-dark.png" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/tool-light.webp" type="image/webp"><img src="../assets/app2/tool-light.png" alt="Two tool rows, Time and Calculator, opened to arguments and results" width="393" height="852" loading="lazy" decoding="async"></picture></div></div><figcaption>Tool rows open to arguments and results.</figcaption></figure>
<figure class="l-shot"><div class="l-phone l-phone--mini" aria-hidden="true"><div class="l-phone__screen"><picture><source srcset="../assets/app2/approval-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/approval-dark.png" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/approval-light.webp" type="image/webp"><img src="../assets/app2/approval-light.png" alt="An approval card for a POST request with Approve, Deny and Edit" width="393" height="852" loading="lazy" decoding="async"></picture></div></div><figcaption>Check the destination before you approve a request.</figcaption></figure>
<figure class="l-shot"><div class="l-phone l-phone--mini" aria-hidden="true"><div class="l-phone__screen"><picture><source srcset="../assets/app2/vision-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/vision-dark.png" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/vision-light.webp" type="image/webp"><img src="../assets/app2/vision-light.png" alt="A photo of shapes described by a vision model, then a calculator call" width="393" height="852" loading="lazy" decoding="async"></picture></div></div><figcaption>Photos go to vision models.</figcaption></figure>
<figure class="l-shot"><div class="l-phone l-phone--mini" aria-hidden="true"><div class="l-phone__screen"><picture><source srcset="../assets/app2/audio-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/audio-dark.png" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/audio-light.webp" type="image/webp"><img src="../assets/app2/audio-light.png" alt="A recorded take in the composer transcribed by the transcribe tool" width="393" height="852" loading="lazy" decoding="async"></picture></div></div><figcaption>Record a take; the model calls transcribe.</figcaption></figure>
<figure class="l-shot"><div class="l-phone l-phone--mini" aria-hidden="true"><div class="l-phone__screen"><picture><source srcset="../assets/app2/models-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/models-dark.png" media="(prefers-color-scheme: dark)"><source srcset="../assets/app2/models-light.webp" type="image/webp"><img src="../assets/app2/models-light.png" alt="The Models tab: On this iPhone with loopl 2B in use and a download in flight, then Browse Hugging Face, Train your own, loopl models, Mine" width="393" height="852" loading="lazy" decoding="async"></picture></div></div><figcaption>Any public repo, your private ones, or Apple's model.</figcaption></figure>
</div>

| | |
|---|---|
| **Chat** | a document, not bubbles: streaming text, folded thinking, tool rows with timing, image attachments, a mic that records a take for `transcribe`, Stop. |
| **Video** | with a Qwen3-VL model loaded, **+ → Photo or Video / Record Video / Video from Files** attaches one clip per message. The chip shows the poster · length · how many frames the model will see (8–32 evenly spaced, sized to this phone's memory and the model's context) · whether the clip had speech. The model sees the frames **natively**; the audio track is **transcribed on the phone** and handed over as text — Qwen3-VL has no ears, and loopl says so rather than pretending. A text-only model gets the words that were spoken and a plain note that it cannot see the frames. → [Video input](../sdk/video.md) |
| **Models** | the catalog plus **Browse Hugging Face** — search, see size, context and whether it fits, download; your private repos under **Mine**; Apple's model on iOS 26. → [Models](models.md) |
| **Settings** | Change the system prompt, tools, appearance and **Offline mode**. Manage [storage](storage.md) or open **Privacy & sharing** for data controls. |
| **History** | Delete local conversations or select finished ones to [share to a private Hugging Face dataset](share-to-hugging-face.md). You review the data and approve each upload. |

## Share a model over Bluetooth

Open **Models → Share on Mesh**. A guest you approve can ask your downloaded model questions from a nearby phone. Want to try it alone? The [Mesh guide](mesh.md) walks you through the one-device demo and a live invitation.

## Tools

The app has local tools for calculations, notes, image generation and more. You review each web request or app link before it runs. [See all tools](tools.md) or [get support](../support.md).

## Sub-agents

When the model calls `use_agent`, the row does not go dark: a **card for each child agent** opens under it — its name, one line of its instructions, the tools it was given, and the child's own stream rendered with the same rows you already know (text, tool rows, approval cards). A status chip says **running · waiting for you · background · done · failed**, with the time it has taken. A child that needs your approval shows the ordinary card *inside* its own; your answer goes to that child. Two helpers in parallel are two stacked cards. A child started in the **background** folds to one chip line (tap to open); while it still runs after the answer, the line stays under the transcript, and when it finishes the parent is woken — a quiet *[use_agent … finished]* line, then its follow-up — never a bubble you did not type. History keeps one summary line per child; the child's rows are not replayed. → [Sub-agents (SDK)](../sdk/sub-agents.md)

## Whose answer is it

A conversation reopened from History is replayed into a **fresh context** — the model never sees the old token history, and the model loaded now may not be the one that wrote those answers. When they differ, a quiet line under the title says so (*Answered by Qwen3.5 2B*), and becomes *Earlier answers by …* as soon as you add a turn. Nothing is shown when the thread and the loaded model agree.

## Keyboard

With a hardware keyboard — iPad, Mac, or an iPhone in a case with one — **⌘N** starts a new conversation, **⌘Y** shows History (the sidebar on iPad, the sheet on iPhone), **⌘.** or **Esc** stops an answer mid-stream, and **⌘↩** sends. Plain Return still makes a newline in the composer. Hold **⌘** on iPad to see the list.

## Requirements

iOS 18+, 8 GB RAM recommended — the app checks memory and disk before a download. MLX needs a device; GGUF also runs on the simulator. Apple's model needs iOS 26 with Apple Intelligence on.

## Motion

Nothing spins. Text fades in by chunk, tool rows open on a spring, details zoom out of the row you tapped, the mark draws itself once at launch. Under Reduce Motion everything is a plain cross-fade.

## Built on the SDK

The app is `App/` in the repository — `Agent` and `Transcript` from `Loopl`, the three runtimes, the iPhone tools and the `LooplUI` components. Read it as the worked example.
