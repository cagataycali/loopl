---
title: "Share on Mesh"
description: "Let a friend use the model on your iPhone or iPad over Bluetooth. Try both sides of a conversation on one device."
hide:
  - navigation
---

# Share on Mesh

Suppose you’re at a festival. The mobile network is busy, your friend needs help writing a message in another language, and only your phone has a model downloaded. **Share on Mesh** lets your friend ask that model over Bluetooth. Their phone displays the answer as yours writes it. Neither phone needs an internet connection during the session.

You’ll need **loopl 1.0 (build 44) or later**. For the two-device version, your friend also needs [Mesh with Programs](https://cagataycali.github.io/bluetooth-messaging/docs/programs.html).

**Choose a model you can share.** A model you trained on your own conversations may repeat details from them. If those chats were private, choose a public model such as **loopl 0.8B** instead.

## Try it on one phone

1. Open **Models** in loopl. Download and open a local model such as **loopl 0.8B**.
2. Open **Share on Mesh → Try a demo on this device**.
3. Tap **Send phrase as guest**, then **Allow demo guest**. The next screen shows a sample question.
4. Tap **Ask the model**. Your downloaded model generates the answer. **End demo** clears the session.

The demo connects two copies of the messaging software in memory. It doesn’t turn on Bluetooth, contact a second device or use a canned answer.

<div class="l-shots l-shots--v2">
<figure class="l-shot"><div class="l-phone l-phone--mini"><div class="l-phone__screen"><picture><source srcset="../../assets/app2/mesh-v2-invite-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><img src="../../assets/app2/mesh-v2-invite-light.webp" alt="Demo invitation with a temporary phrase and a three-minute timer" width="438" height="951" loading="lazy" decoding="async"></picture></div></div><figcaption>Send the phrase privately.</figcaption></figure>
<figure class="l-shot"><div class="l-phone l-phone--mini"><div class="l-phone__screen"><picture><source srcset="../../assets/app2/mesh-v2-allow-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><img src="../../assets/app2/mesh-v2-allow-light.webp" alt="The host can inspect the full guest ID before approving a connection" width="438" height="951" loading="lazy" decoding="async"></picture></div></div><figcaption>Check the guest ID.</figcaption></figure>
<figure class="l-shot"><div class="l-phone l-phone--mini"><div class="l-phone__screen"><picture><source srcset="../../assets/app2/mesh-v2-answer-dark.webp" type="image/webp" media="(prefers-color-scheme: dark)"><img src="../../assets/app2/mesh-v2-answer-light.webp" alt="A local Qwen model drafts a meetup message in the on-device Mesh demo" width="438" height="951" loading="lazy" decoding="async"></picture></div></div><figcaption>See the answer from your model.</figcaption></figure>
</div>

## Invite a friend

| On your iPhone or iPad with loopl | On your friend’s device with [Mesh](https://cagataycali.github.io/bluetooth-messaging/docs/programs.html) |
|---|---|
| Open a downloaded model. Tap **Models → Share on Mesh → Start Bluetooth**. Allow Bluetooth if prompted. | Turn on Bluetooth and open Mesh. Find the temporary name that starts with **loopl** under **Start a chat**. |
| Show your friend the temporary ID. Tap **Show verification code** to display a QR code without the phrase. | Open a **private chat** with that device. Select **Verify device** or **Verify** and scan the code, or compare the eight groups of digits. |
| Tap **Back to phrase** and show it privately. The invitation lasts three minutes. | Send the phrase exactly as shown in the **private chat**. Keep it out of public chats. |
| Compare the guest ID on your screen with the one on their device. Tap **Allow this device** only if all eight groups match. | On iPhone, your own ID is under **You and the mesh**. After approval, tap **Open program** in the chat or look for the host under **Programs**. |
| Keep the share screen open. You can see when the model is working and when the other device confirms delivery. | Write a question and choose **Ask**. Check the program ID and sharing details, then choose **Allow and ask**. |

The QR code checks the host’s temporary ID. The invitation finds the right guest. The host still has to approve them. Each new session creates a fresh name, ID and phrase. A regular chat message never starts model inference.

## What to ask

Try “Write a short message in Spanish asking everyone to meet at the blue tent at six.” Choose **Send note** to supply context for the next question. A new note replaces the previous one. Questions start fresh, so include anything the model should know.

With a compatible vision model, Mesh can send a small camera photo with a question. For example, ask what a sign says. Text models only accept text. This program doesn’t accept live audio. Check important details in generated answers.

On models listed at one billion parameters or less, loopl uses the most likely next token for guest questions. This helps small models keep details like meeting times consistent. Your personal chat settings stay the same.

## What stays private

Nearby devices can see the temporary name and ID. After approval, they may see a program listing. Only the approved guest can use the program. The guest’s questions and replies are encrypted between the two devices, even if other Mesh devices relay them. A guest can save the answers they receive.

The program can use just the loaded model, the guest’s question, an optional note and a supported photo. It can’t run the host’s tools or read their chats, saved notes, files, camera, microphone or accounts. Guest conversations aren’t added to loopl History. See [Privacy](../privacy.md).

## End the session

Tap **Stop sharing**. Locking the device, leaving loopl, switching models or losing the connection also ends access. A session ends after ten idle minutes or one hour in total. **Keep screen awake** is optional and uses more battery.

If you don’t see the program, keep both apps open, check the IDs and make sure the host approved the invitation. Move closer or bring another Mesh device into range. Only one guest can ask at a time. For help, [contact support](../support.md).
