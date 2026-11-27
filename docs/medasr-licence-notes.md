# MedASR: licence and model notes

Checked 27 Nov 2026 from Google's own pages. Not legal advice; a lawyer must confirm before the model ships.

Sources: [Terms of Use](https://developers.google.com/health-ai-developer-foundations/terms) (last modified 15 Nov 2024),
[Prohibited Use Policy](https://developers.google.com/health-ai-developer-foundations/prohibited-use-policy),
[model card](https://developers.google.com/health-ai-developer-foundations/medasr/model-card),
[paper](https://arxiv.org/abs/2605.16555).

## Can it ship in a paid product?

The terms have no non-commercial clause and allow distributing the model and modified versions (converted,
quantised or fine-tuned), on these conditions:

- Put the use restrictions of section 3.2 into our own licence agreement as an enforceable provision, and tell users.
- Give every recipient a copy of the terms.
- Mark modified files as modified.
- Ship a notice file with the text: "HAI-DEF is provided under and subject to the Health AI Developer Foundations
  Terms of Use found at https://developers.google.com/health-ai-developer-foundations/terms".
- Our own terms must not conflict with Google's. No Google trademark or endorsement rights are granted.

## Conditions that matter for a medical product

- **Regulatory.** "You must, when applicable, seek Health Regulatory Authorization from the relevant Health
  Regulatory Authority." Whether dictation software needs this in India is a question for a lawyer.
- **Google must not become a "manufacturer".** No use "that could cause a Health Regulatory Authority to deem
  Google to be a 'manufacturer' of a medical device". Google may terminate if a regulator may deem it so, and we
  would then have to stop using and distributing every copy.
- **Remote restriction.** Google "reserves the right to restrict (remotely or otherwise) usage".
- **Model card.** Outputs "are not intended to directly inform clinical diagnosis, patient management decisions,
  treatment recommendations" and "require independent verification"; the model is "not intended to be used without
  appropriate validation, adaptation, or making meaningful modification by developers".
- **Prohibited uses** include automated decisions in healthcare and misleading claims of capability.
- **Indemnity.** We would "defend and indemnify Google", including for injury resulting from our use.
- **Law.** California law, Santa Clara courts. Provided "as is".
- **No geography limit.** India is not excluded.

## The model

- Conformer with CTC output, 105M parameters, English only, 16 kHz mono.
- Trained on more than 5,000 hours of de-identified physician dictation, including radiology.
- Google's reported word error rate on its radiology dictation set: 6.6%, or 4.6% with a language model; Whisper
  large v3 scores 25.3% on the same set.
- Stated limits: dates, newer terminology, noisy audio.
- **Accents.** "Most training data comes from speakers where English is their first language and were raised in the
  United States. The base model's performance may be lower for other types of speakers, necessitating the need for
  fine-tuning." No Indian-accent figures were found.
- Fine-tuning is supported, with an official notebook.

## What this means for us

- Shipping it looks permitted, with the notice file, a copy of the terms and the pass-through clause in our licence.
- It fits a product positioned as transcription that the radiologist verifies and signs, which is our design.
- The risks to weigh: the termination and remote-restriction clauses (a dependency Google can end), the indemnity,
  and unproven accuracy on Indian accents.
- Keep the engine swappable. The `SpeechEngine` interface already makes MedASR one option among several, so the
  product does not depend on it.

## Not verified

The Hugging Face card (gated), the licence status of the third-party sherpa-onnx export, whether Google can amend
the terms unilaterally, and any Indian-accent accuracy.
