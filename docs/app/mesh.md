---
title: "Share on Mesh"
description: "Let a friend use the model on your iPhone or iPad over Bluetooth. Try both sides of a conversation on one device."
hide:
  - navigation
---

# Share on Mesh

Your friends are at a festival and the mobile network is busy. One friend wants to turn a few meeting details into a message for the group. Only your phone has a model downloaded. **Share on Mesh** lets your friend ask that model over Bluetooth. Their phone displays the answer as yours writes it. Neither phone needs an internet connection during the session.

You’ll need **loopl 1.0 (build 44) or later**. For the two-device version, your friend also needs [Mesh with Programs](https://cagataycali.github.io/bluetooth-messaging/docs/programs.html).

**Choose a model you can share.** Use a downloaded model. Apple Intelligence is for your own chats. A model you trained on private conversations may repeat details from them. To avoid sharing those details, choose a public model such as **loopl 0.8B**.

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

| **loopl** · Host | **Mesh** · Guest |
|---|---|
| Open a downloaded model. Tap **Models → Share on Mesh → Start Bluetooth**. | Turn on Bluetooth. Find the temporary **loopl** name under **Start a chat**. |
| Tap **Show verification code** to display your ID. | Open the **private chat**. Tap **Verify device** or **Verify**. Scan the code or compare all eight groups. |
| Tap **Back to phrase**. Show the phrase privately. It lasts three minutes. | Send the phrase in that private chat. Keep it out of public chats. |
| Compare their ID with the one on your screen. Tap **Allow this device** only if all eight groups match. | In **Chats**, tap the profile icon → **You and the mesh → Your code**. Show the host your ID. |
| Keep the sharing screen open. It shows when your model is working and when the reply arrives. | Return to the chat. Tap **Open program**, type a question and tap **Ask**. Check the ID and choose **Allow and ask**. |

The host’s QR code lets the guest check the temporary ID. It doesn’t contain the phrase. In build 44, the host checks the guest’s ID by comparing the digits. On versions with **Scan guest code**, the host can check the guest’s QR code instead. If the codes don’t match, stop and check which device sent the phrase.

The host always approves the guest separately. Each new session creates a fresh name, ID and phrase. A regular chat message never starts the model.

## What to ask

Try “Write a short message asking everyone to meet at the blue tent at 6 pm.” Read the reply and check the time and place before sharing it.

To use a note, send these two messages in the program.

1. **Send note** — “Picnic at the blue tent at 6 pm. Bring sandwiches.”
2. **Ask** — “Turn my note into a short invitation. Include the place, time and what to bring.”

The note applies to one question. Sending a second note before you ask replaces the first. Questions start fresh, so include anything the model should know. For example, send “Our train leaves from Gate 8 at 9 am” as a new note and ask “What time and gate does my note say?”

With a compatible vision model, Mesh can send a small camera photo with a question. For example, ask what a sign says. Text models only accept text. This program doesn’t accept live audio. Check important details in generated answers.

Small models can miss details, repeat a line or leave a translation in the original language. If an answer looks wrong, try a shorter question or ask the host to use a more capable model. The guest can’t use the host’s translation tools.

On models listed at one billion parameters or less, loopl uses the most likely next token for guest questions. This helps small models keep details like meeting times consistent. Your personal chat settings stay the same.

## What stays private

Nearby devices can see the temporary name and ID. After approval, they may see a program listing. Only the approved guest can use the program. The guest’s questions and replies are encrypted between the two devices, even if other Mesh devices relay them. A guest can save the answers they receive.

The program can use just the loaded model, the guest’s question, an optional note and a supported photo. It can’t run the host’s tools or read their chats, saved notes, files, camera, microphone or accounts. Guest conversations aren’t added to loopl History. See [Privacy](../privacy.md).

## End the session

Tap **Stop sharing**. Locking the device, leaving loopl, switching models or losing the connection also ends access. A session ends after ten idle minutes or one hour in total. **Keep screen awake** is optional and uses more battery.

If you don’t see the program, keep both apps open, check the IDs and make sure the host approved the invitation. Move closer or bring another Mesh device into range. Only one guest can ask at a time. For help, [contact support](../support.md).
