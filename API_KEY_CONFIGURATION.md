# API Key Configuration Guide

Complete guide for configuring API keys for all LLM models in FileOrganizerApp.

## 📋 Supported LLM Services

1. **Ollama** (Local AI) - No API key needed
2. **OpenAI** (ChatGPT) - Requires API key
3. **Anthropic** (Claude) - Requires API key

The app needs one of these. There is no rule-based mode: without an available service, **Dry Run** tells you what to set up.

---

## 🔑 Setting an API Key

### In the app (recommended)

Open **Settings**, paste the key, test it, and save it. You can also remove it there.

### In Terminal

The commands below are for the app bundle (`FileOrganizerApp.app`). When you start the app with `swift run`, macOS keeps its settings under another name: use `FileOrganizerApp` instead of `com.fileorganizer.app`.

#### OpenAI API Key
```bash
# Set OpenAI API key
defaults write com.fileorganizer.app openai_api_key "sk-your-openai-api-key-here"

# Verify it's set
defaults read com.fileorganizer.app openai_api_key

# Remove API key
defaults delete com.fileorganizer.app openai_api_key
```

#### Anthropic API Key
```bash
# Set Anthropic API key
defaults write com.fileorganizer.app anthropic_api_key "sk-ant-your-anthropic-api-key-here"

# Verify it's set
defaults read com.fileorganizer.app anthropic_api_key

# Remove API key
defaults delete com.fileorganizer.app anthropic_api_key
```

### Environment variable (evaluation tests only)

The app does not read keys from the environment. The [evaluation tests](FileOrganizerApp/Docs/Testing/EVALUATION.md) accept an OpenAI key this way:

```bash
OPENAI_API_KEY="sk-..." swift test --filter ClassifierComparisonTests.testCompareAllWithOpenAIWhenKeyConfigured
```

---

## 🔐 Getting API Keys

### OpenAI (ChatGPT)

1. **Get API Key:**
   - Visit: https://platform.openai.com/api-keys
   - Sign up or log in
   - Click "Create new secret key"
   - Copy the key (starts with `sk-`)
   - ⚠️ **Save it immediately** - you won't see it again!

2. **API Key Format:**
   - Starts with: `sk-`
   - Example: `sk-proj-abc123def456...`

3. **Default Model:** `gpt-5.6-terra`
   - Set in one place: `OpenAILLMService.defaultModel`. The key test in Settings uses the same model
   - `gpt-4` and `gpt-3.5-turbo` were [shut down on 2026-10-23](https://developers.openai.com/api/docs/deprecations)

4. **Default Settings:**
   - `maxTokens`: 4096, including the model's reasoning
   - Reasoning effort: low. No temperature, because reasoning models reject it

### Anthropic (Claude)

1. **Get API Key:**
   - Visit: https://console.anthropic.com/
   - Sign up or log in
   - Go to "API Keys" section
   - Click "Create Key"
   - Copy the key (starts with `sk-ant-`)
   - ⚠️ **Save it immediately** - you won't see it again!

2. **API Key Format:**
   - Starts with: `sk-ant-`
   - Example: `sk-ant-api03-abc123def456...`

3. **Default Model:** `claude-sonnet-5-6`
   - Used for filing and for the key test in Settings
   - Set in one place: `AnthropicLLMService.defaultModel`
   - Anthropic retires old models, and requests to them then fail. Dates and replacements are on its [model list](https://platform.claude.com/docs/en/about-claude/model-deprecations).

4. **Default Settings:**
   - `maxTokens`: 4096. This includes the model's thinking, so a low limit can end the answer before any text.
   - `effort`: `low`
   - No `temperature`: current models reject it

### Ollama (Local - No API Key)

1. **Installation:**
   ```bash
   # macOS
   brew install ollama
   
   # Or download from: https://ollama.ai
   ```

2. **Start Ollama:**
   ```bash
   ollama serve
   ```

3. **Download a Model:**
   ```bash
   ollama pull qwen2.5:7b
   ```

4. **Default Settings:**
   - `baseURL`: `http://localhost:11434`
   - `model`: `qwen2.5:7b`
   - `temperature`: 0.1
   - `topP`: 0.95
   - `topK`: 40

---

## ⚙️ Advanced Configuration

### Custom Model Selection

The model is chosen in code, in `updateClassificationManager()` in `AIClassificationView.swift`. There is no setting for it yet.

#### OpenAI
```swift
let llmService = OpenAILLMService(
    apiKey: "sk-...",
    model: "gpt-5.6-sol",  // Change model
    maxTokens: 8192        // Change max tokens
)
```

#### Anthropic
```swift
let llmService = AnthropicLLMService(
    apiKey: "sk-ant-...",
    model: "claude-opus-5-6",  // Change model
    maxTokens: 8000            // Change max tokens
)
```

#### Ollama
```swift
let llmService = OllamaLLMService(
    baseURL: URL(string: "http://localhost:11434"),
    model: "llama3.1:8b",     // Change model (pull it first)
    temperature: 0.2,         // Change temperature
    topP: 0.9,                // Change top_p
    topK: 50                  // Change top_k
)
```

---

## 🔍 Verification

### Check if API Keys are Configured

#### In Terminal:
```bash
# Check OpenAI key
defaults read com.fileorganizer.app openai_api_key

# Check Anthropic key
defaults read com.fileorganizer.app anthropic_api_key
```

#### In Swift:
```swift
let hasOpenAI = !(UserDefaults.standard.string(forKey: "openai_api_key") ?? "").isEmpty
let hasAnthropic = !(UserDefaults.standard.string(forKey: "anthropic_api_key") ?? "").isEmpty

print("OpenAI configured: \(hasOpenAI)")
print("Anthropic configured: \(hasAnthropic)")
```

#### In App:
- The service selection UI will show which services are available
- Services with configured API keys will be enabled
- Services without API keys are marked "(Unavailable)" and cannot be chosen

---

## 🔒 Security Best Practices

### Current Implementation (UserDefaults)
- ⚠️ **Warning**: API keys are stored in UserDefaults (plain text)
- ✅ **Better**: Should use Keychain for secure storage (see below)

### Recommended: Use Keychain

The app should migrate to Keychain storage. Example implementation:

```swift
import Security

class KeychainManager {
    static let shared = KeychainManager()
    
    private let service = "com.fileorganizer.app"
    
    func store(apiKey: String, for serviceName: String) throws {
        let data = apiKey.data(using: .utf8)!
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(service).\(serviceName)",
            kSecAttrAccount as String: "apiKey",
            kSecValueData as String: data
        ]
        
        SecItemDelete(query as CFDictionary)
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw NSError(domain: "KeychainError", code: Int(status))
        }
    }
    
    func retrieve(for serviceName: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(service).\(serviceName)",
            kSecAttrAccount as String: "apiKey",
            kSecReturnData as String: true
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess,
              let data = result as? Data,
              let apiKey = String(data: data, encoding: .utf8) else {
            return nil
        }
        
        return apiKey
    }
}

// Usage:
try KeychainManager.shared.store(apiKey: "sk-...", for: "openai")
let key = KeychainManager.shared.retrieve(for: "openai")
```

---

## 📊 Service Comparison

| Service | API Key Required | Cost | Speed | Privacy | Models |
|---------|-----------------|------|-------|---------|--------|
| **Ollama** | ❌ No | Free | Medium | ✅ 100% Private | qwen2.5:7b (default) |
| **OpenAI** | ✅ Yes | Paid | Fast | ⚠️ Cloud | gpt-5.6-terra (default) |
| **Anthropic** | ✅ Yes | Paid | Fast | ⚠️ Cloud | claude-sonnet-5-6 (default) |

---

## 🛠️ Troubleshooting

### API Key Not Working

1. **Verify key is set:**
   ```bash
   defaults read com.fileorganizer.app openai_api_key
   ```

2. **Check key format:**
   - OpenAI: Should start with `sk-`
   - Anthropic: Should start with `sk-ant-`

3. **Test API key directly:**
   ```bash
   # Test OpenAI
   curl https://api.openai.com/v1/models \
     -H "Authorization: Bearer sk-your-key-here"
   
   # Test Anthropic
   curl https://api.anthropic.com/v1/messages \
     -H "x-api-key: sk-ant-your-key-here" \
     -H "anthropic-version: 2023-06-01" \
     -H "Content-Type: application/json" \
     -d '{"model":"claude-sonnet-5-6","max_tokens":1024,"messages":[{"role":"user","content":"test"}]}'
   ```

### Service Not Available in UI

- Check if API key is configured
- If you set the key in Terminal, check that you used the right name (see above) and restart the app
- Check the reason shown under **Needs Review**: failed requests are listed there

### Rate Limiting

- OpenAI: Check your rate limits at https://platform.openai.com/account/limits
- Anthropic: Check your rate limits at https://console.anthropic.com/settings/limits
- Consider using Ollama for unlimited local requests

---

## 📝 Quick Reference

### Storage Keys
- OpenAI: `openai_api_key`
- Anthropic: `anthropic_api_key`

### Default Models
- OpenAI: `gpt-5.6-terra`
- Anthropic: `claude-sonnet-5-6`
- Ollama: `qwen2.5:7b`

### API Endpoints
- OpenAI: `https://api.openai.com/v1/chat/completions`
- Anthropic: `https://api.anthropic.com/v1/messages`
- Ollama: `http://localhost:11434/api/generate`
