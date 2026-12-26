# Choosing local models for Whichbit

Whichbit recommends one model at a time. Changing the task updates the suggestion, and downloading requires a click. No notebook content or hardware profile is sent to a recommendation service.

## Current choices

| Task | First choice | Why |
| --- | --- | --- |
| Everyday, Summaries, Writing | [Google Gemma 4 12B](https://ai.google.dev/gemma/docs/core/model_card_4) | General document work with a download of about 8 GB. |
| Compare sources | [OpenAI GPT-OSS 20B](https://openai.com/index/introducing-gpt-oss/) | A reasoning model for comparing claims. About 13.8 GB. |
| Quick answers | [Google Gemma 3 4B](https://ollama.com/library/gemma3:4b) | A smaller download for short questions. About 3.4 GB. |

At the default 8K context with adequate disk space, a 24 GB Mac can be offered all three. A 16 GB Mac gets Gemma 4 for comparisons. On an 8 GB Mac, Whichbit prefers [Meta Llama 3.2 3B](https://ollama.com/library/llama3.2:3b), with Gemma 3 1B as the smallest fallback. Longer context settings may leave no comfortable fit.

These are estimates. The app accounts for model bytes, inference overhead, context and memory for other applications. It checks storage on the home volume and recognizes installed tags and known aliases. A separate Ollama installation can store models elsewhere. Sizes can change as [Gemma](https://ollama.com/library/gemma4/tags) and [GPT-OSS](https://ollama.com/library/gpt-oss/tags) tags change. The Mac and workload still affect actual speed.

## Candidates for future testing

| Publisher and local version | Why test it | What to check |
| --- | --- | --- |
| [Mistral AI](https://huggingface.co/mistralai/Ministral-3-8B-Instruct-2512) · [Ministral 3 8B](https://ollama.com/library/ministral-3/tags) · 6 GB | Apache 2.0 model designed for local deployment. A candidate for 16 GB Macs. | Compare multilingual summaries and citation accuracy with Gemma 4 12B at the same context. |
| [Microsoft](https://huggingface.co/microsoft/Phi-4-mini-instruct) · [Phi-4 Mini](https://ollama.com/library/phi4-mini/tags) · 2.5 GB | MIT-licensed compact text model. A candidate for quick answers on 8 GB Macs. | Measure response time, correct references and unsupported answers against Llama 3.2 3B. |
| [IBM](https://huggingface.co/ibm-granite/granite-4.0-micro) · [Granite 4 Micro](https://ollama.com/library/granite4/tags) · 2.1 GB | Apache 2.0 model with a small local download. A candidate for structured document work. | Test valid quiz and briefing output, table extraction and conflicting passages. |

The candidates are available through the Ollama directory. They have not been added to automatic recommendations. [Apple Foundation Models](https://developer.apple.com/documentation/foundationmodels) would require a separate integration. [Inkling 2 Small](https://ollama.com/library/inkling-2-small/tags) starts around 394 GB locally, outside the target range for typical laptops.

## Evaluation

Check the publisher’s model card, use terms, release provenance and available updates. Record the exact Ollama tag and digest, hardware, context and memory pressure. Run the same fictional sources on each candidate with cloud features disabled. Include an unanswerable question and two sources that disagree. Review whether each citation actually supports the claim, even when the output parses. Compare time to first answer, peak memory and repeated Studio runs before promoting a candidate. An open license alone cannot establish accuracy or trustworthiness.
