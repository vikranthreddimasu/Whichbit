# Choosing local models for Whichbit

Whichbit recommends one model at a time. Changing the task updates the suggestion, and downloading requires a click. No notebook content or hardware profile is sent to a recommendation service.

## Current choices

| Task | First choice | Why |
| --- | --- | --- |
| Everyday, Summaries, Writing | [Google Gemma 4 12B](https://ollama.com/library/gemma4:12b) | General document work with a download of about 8 GB. |
| Compare sources | [OpenAI GPT-OSS 20B](https://ollama.com/library/gpt-oss:20b) | A reasoning model for comparing claims. About 13.8 GB. |
| Quick answers | [Google Gemma 3 4B](https://ollama.com/library/gemma3:4b) | A smaller download for short questions. About 3.4 GB. |

At the default 8K context with adequate disk space, a 24 GB Mac can be offered all three. A 16 GB Mac gets Gemma 4 for comparisons. On an 8 GB Mac, Whichbit prefers [Meta Llama 3.2 3B](https://ollama.com/library/llama3.2:3b), with Gemma 3 1B as the smallest fallback. Longer context settings may leave no comfortable fit.

These are estimates. The app accounts for model bytes, inference overhead, context and memory for other applications. It checks storage on the home volume and recognizes installed tags and known aliases. A separate Ollama installation can store models elsewhere. Sizes can change as [Gemma](https://ollama.com/library/gemma4/tags) and [GPT-OSS](https://ollama.com/library/gpt-oss/tags) tags change. The Mac and workload still affect actual speed.

## Using another model

Open **Settings → Local models** to browse the directory or enter an exact tag. Directory listings do not guarantee compatibility. Choose a local chat model and check its license. Test it with a question whose answer you know, then follow the citation. Studio also needs reliable structured output. See [testing](TESTING.md) for live checks.
