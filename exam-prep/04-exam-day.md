# SC-500 practice assessment, logistics and exam-day plan

## Official free resources

| Resource | Link | Use it |
|---|---|---|
| Practice assessment (free, official) | http://aka.ms/SC500-PA (sign in to AI Skills Navigator, then launch the Practice Assessment) | Sunday cold baseline, Friday final check. Target 85%+ |
| Exam sandbox (UI demo) | https://aka.ms/examdemo | 5 minutes Sunday, to learn the review screen, case-study tabs, drag-and-drop and multi-select behaviour |
| Study guide (skills measured) | https://aka.ms/SC500-StudyGuide | The authoritative outline |
| Certification page and booking | https://learn.microsoft.com/credentials/certifications/cloud-and-ai-security-engineer-associate/ | Schedule or reschedule through Pearson VUE |
| Retake policy | https://learn.microsoft.com/credentials/support/retake-policy | First retake after 24 hours |
| Exam duration and experience | https://learn.microsoft.com/credentials/support/exam-duration-exam-experience | Question types and time |

Price depends on your country; Pearson VUE shows it when you book **(not stated on Learn)**.

## Tonight (Sunday) checklist

- [ ] Open your Learn profile > Exam dashboard and confirm the date, time and time zone of the booking.
- [ ] Confirm the name on the booking matches your government ID exactly.
- [ ] Online exam: run the Pearson VUE system test on the exact computer, network and room you'll use. Corporate laptops often fail because of VPNs, proxies or endpoint agents.
- [ ] Test-centre exam: check the address and travel time, and plan to arrive 30 minutes early.
- [ ] Need to move it? Rescheduling is free if it's more than 24 hours before the appointment **(Pearson VUE policy as commonly stated; check your confirmation email)**.

## Online-proctored rules (Pearson OnVUE), in brief

These are standard Pearson VUE rules; check the confirmation email for the current version.

- Start check-in 30 minutes early. You'll photograph your ID, face and the four sides of the room.
- Clear desk. No second monitor, phone within reach, notes, watch, headphones or food. Water in a clear glass is usually allowed.
- Stay in camera view, don't read questions aloud, and don't cover your mouth. Any of these can end the exam.
- Use the built-in whiteboard instead of paper.
- Close everything else on the computer, including chat apps and sync clients.

## Time strategy (120 minutes)

Learn's exam-experience page says associate exams typically have **40-60 questions**. SC-500 is listed at 120 minutes, which matches the associate format for exams that **may contain labs** (120 minutes exam time, 140 minutes seat time). Breaks are allowed, but **you can't return to any question you saw before a break**, so finish your review of a section before you take one.

1. **First pass:** answer every question, about 1.5 minutes each. If you're unsure, pick your best answer and **mark it for review**. Never leave a blank, because there's no penalty for guessing.
2. **Case study:** read the **requirements** first, then the question, then hunt only for the relevant facts in the tabs. Once you leave a case study you can't return to it.
3. **Yes/No series** (same scenario, different solutions): judge each one on its own. You can't go back to these after answering.
4. **Second pass:** revisit marked questions with whatever time is left. Change an answer only if you find a specific fact that proves the first one wrong.

## How to decode SC-500 questions

- **"Least privilege" / "minimize administrative effort" / "minimize cost"** decide between two technically correct answers. Underline them.
- **Plane test:** is the ask about managing the resource (management plane, Azure RBAC role like Contributor) or touching the data (data plane, role like Storage Blob Data Reader or Key Vault Secrets User)?
- **Prevent vs detect:** prevent = Policy Deny, guardrails, WAF Prevention, NSG/AVNM Deny, CA block. Detect = Defender plans, Sentinel, audit.
- **Scope words:** "all subscriptions" or "future resources" point to management groups, initiatives, AVNM, blueprint-level CA, org-level connectors.
- **"Without changing permissions"** for Copilot means Restricted Content Discovery.
- **Old names:** if an answer says Azure AI Foundry, Azure AI User, content filters, Guest Configuration, or Copilot for Security, treat it as the current product.

## Saturday morning

- 20 minutes on the cheat sheet's decision tables and the "Dates" table. Nothing new.
- Eat, water, bathroom before check-in.
- After the exam you see pass/fail immediately, with a score report by domain. If it's a fail, screenshot the domain breakdown, and the error-log method plus this kit is your retake plan (first retake allowed after 24 hours).
