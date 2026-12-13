# SC-500 exam prep kit

Exam: **SC-500: Implementing End-to-End Security Controls for Cloud and AI Workloads**
Certification: Microsoft Certified: Cloud and AI Security Engineer Associate
Exam date assumed: **Saturday 2026-12-19** (the Saturday after Sunday 2026-12-13). If your booking is 2026-12-26, use the stretch note at the bottom of the study plan.

Everything here was checked against Microsoft Learn on **2026-12-13**. The official skills outline was last updated on Learn on 2026-05-13, and it matches the outline this repo's labs were built on (2026-08-18). No domains or bullets changed since then.

## Files, in the order you use them

| File | Use it for | When |
|---|---|---|
| [01-study-plan.md](01-study-plan.md) | Day-by-day plan to exam day, mapped to your lab days, plus the gaps your labs don't cover | Read tonight, follow daily |
| [02-cheat-sheet.md](02-cheat-sheet.md) | High-yield facts, SKU/plan tables, "which tool for which scenario" decision tables, renamed products | Daily, and the last read on Friday |
| [03-practice-questions.md](03-practice-questions.md) | 124 exam-style questions (single, multi-select, ordering, case studies) with answers, explanations and Learn links | One domain block per day, then a full mixed run Friday |
| [04-exam-day.md](04-exam-day.md) | Official practice assessment, sandbox, booking, ID, online-proctor rules, time strategy | Tonight (booking checks) and Saturday morning |
| [errors-log.md](errors-log.md) | Your own log of every question you miss and why | Fill it in every day |

## Exam facts (verified 2026-12-13)

| Item | Value | Source |
|---|---|---|
| Passing score | 700 of 1000 | [Study guide](https://learn.microsoft.com/credentials/certifications/resources/study-guides/sc-500) |
| Duration | 120 minutes, proctored, may include interactive components | [Certification page](https://learn.microsoft.com/credentials/certifications/cloud-and-ai-security-engineer-associate/) |
| Domains | Identity/access/governance 20-25%, Storage/databases/networking 25-30%, Compute (incl. AI) 20-25%, Posture and monitoring 20-25% | Study guide |
| Free practice assessment | http://aka.ms/SC500-PA (sign in to AI Skills Navigator, then launch the Practice Assessment) | Study guide |
| Exam sandbox (try the UI) | https://aka.ms/examdemo | Study guide |
| Retake | 24 hours after a first failed attempt; later waits are longer | [Retake policy](https://learn.microsoft.com/credentials/support/retake-policy) |
| AZ-500 | Retired 2026-08-31; SC-500 is the replacement | Third-party guide (Charbel Nemnom); not stated on the Learn cert page |

## How to use the question bank

1. Answer a block without looking at the answers. Mark a confidence (sure / 50-50 / guess).
2. Check answers. Any miss **or** any lucky guess goes into `errors-log.md` with the one fact you lacked.
3. Re-read only the cheat-sheet section for that fact. Don't reread whole modules.
4. Friday: redo only the questions in your error log.

## What could not be verified

These are flagged inline with **(unverified)** wherever they appear:

- The Learn certification page does not mention AZ-500; its retirement date comes from a third-party guide.
- Exam price (depends on your country; see Pearson VUE when booking).
- Defender EASM asset states other than "Approved Inventory" (the Learn page lists only that one as billable). The other states listed in the cheat sheet come from earlier Learn versions.
- Defender for AI Services pricing basis (Learn's onboarding page doesn't state it).
- Exact SC-500 question count. Learn says associate exams typically have 40-60 questions, but doesn't give a per-exam number.

Exam questions are written months before delivery, so expect some older names (for example "Azure AI User", "content filters", "Azure AI Foundry"). The cheat sheet lists old and new names side by side.
