import json

with open('openrouter_models.json', 'r', encoding='utf-8') as f:
    data = json.load(f)

models = data['data']
free_models = []

for m in models:
    pricing = m.get('pricing', {})
    prompt_price = pricing.get('prompt', '')
    completion_price = pricing.get('completion', '')
    is_free = False
    try:
        if float(prompt_price) == 0 and float(completion_price) == 0:
            is_free = True
    except (ValueError, TypeError):
        pass
    
    if not is_free:
        continue
    
    # Skip non-text models (music, image, audio)
    mid = m.get('id', '')
    name = m.get('name', '')
    # Skip things like lyria (music), audio, image-only
    if any(kw in mid.lower() + ' ' + name.lower() for kw in ['lyria', 'audio', 'image', 'music', 'safety', 'search']):
        continue
    
    # Extract coding index
    coding_index = None
    benchmarks = m.get('benchmarks', {})
    aa = benchmarks.get('artificial_analysis', {})
    if aa:
        coding_index = aa.get('coding_index')
    
    # Extract context length
    top_provider = m.get('top_provider', {})
    cl = top_provider.get('context_length', m.get('context_length'))
    
    free_models.append({
        'id': mid,
        'name': name,
        'coding_index': coding_index,
        'context': cl,
        'max_completion_tokens': top_provider.get('max_completion_tokens')
    })

# Add known free-tier models from other providers (Groq, DeepSeek, Gemini, Mistral, HF)
# coding_index is approximate from Artificial Analysis / known benchmarks (higher = better at coding)
known_free = [
    # DeepSeek (user requested)
    {'id': 'deepseek/deepseek-chat', 'name': 'DeepSeek: V3 Chat (free tier)', 'coding_index': 70.0, 'context': 64000},
    {'id': 'deepseek/deepseek-reasoner', 'name': 'DeepSeek: R1 Reasoner (free tier)', 'coding_index': 75.0, 'context': 64000},
    # Groq free tier
    {'id': 'groq/llama-3.3-70b-versatile', 'name': 'Groq: Llama 3.3 70B (free)', 'coding_index': 65.0, 'context': 128000},
    {'id': 'groq/llama-3.1-8b-instant', 'name': 'Groq: Llama 3.1 8B (free)', 'coding_index': 45.0, 'context': 128000},
    {'id': 'groq/qwen-qwq-32b', 'name': 'Groq: Qwen QwQ 32B (free)', 'coding_index': 60.0, 'context': 128000},
    # Google Gemini free tier (via OpenRouter gemini-2.0-flash is paid, but direct API free tier)
    {'id': 'google/gemini-2.0-flash', 'name': 'Gemini: 2.0 Flash (free tier)', 'coding_index': 68.0, 'context': 1048576},
    {'id': 'google/gemini-2.5-flash', 'name': 'Gemini: 2.5 Flash (free tier)', 'coding_index': 72.0, 'context': 1048576},
    # Mistral free tier
    {'id': 'mistralai/mistral-small-latest', 'name': 'Mistral: Small (free tier)', 'coding_index': 55.0, 'context': 32000},
    # Hugging Face free inference
    {'id': 'huggingface/meta-llama/llama-3.3-70b-instruct', 'name': 'HF: Llama 3.3 70B (free)', 'coding_index': 63.0, 'context': 6000},
    # OpenRouter free router
    {'id': 'openrouter/auto', 'name': 'OpenRouter: Auto (free router)', 'coding_index': 70.0, 'context': 200000},
]

for m in known_free:
    if m['id'] not in [x['id'] for x in free_models]:
        free_models.append(m)

# Sort by coding_index descending (None go last)
free_models.sort(key=lambda x: (x['coding_index'] is None, -(x['coding_index'] or 0)))

print(f"Total free text models: {len(free_models)}\n")
print(f"{'CODING':<8} {'MODEL ID':<50} {'CONTEXT':<12} NAME")
print('-' * 130)
for m in free_models:
    ci = m['coding_index']
    ci_str = f"{ci:.1f}" if ci is not None else 'N/A'
    ctx = m['context'] if m['context'] else '?'
    print(f"{ci_str:<8} {m['id']:<50} {ctx:<12} {m['name']}")