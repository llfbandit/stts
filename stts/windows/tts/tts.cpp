#include "tts.h"
#include "../utils.h"

#include <algorithm>

namespace stts {

    Tts::Tts(EventStreamHandler* stateEventHandler, EventStreamHandler* progressEventHandler) :
        m_stateEventHandler(stateEventHandler),
        m_progressEventHandler(progressEventHandler),
        m_pVoice(NULL),
        m_pitch(0),
        m_isPaused(false)
    {
    }

    Tts::~Tts() {
        // The event channels may already be gone.
        Release(false);
    }

    bool Tts::IsSupported()
    {
        return CreateVoice() == S_OK;
    }

    // static
    void __stdcall Tts::SpeakEndNotifyCallback(WPARAM wParam, LPARAM lParam) {
        auto pThis = (Tts*)wParam;

        CSpEvent event;
        while (event.GetFrom(pThis->m_pVoice) == S_OK)
        {
            if (SPEI_WORD_BOUNDARY == event.eEventId)
            {
                // lParam is the position of the word in the input, wParam its length.
                pThis->OnWordBoundary(event.ulStreamNum, static_cast<ULONG>(event.lParam), static_cast<ULONG>(event.wParam));
            }
            else if (SPEI_START_INPUT_STREAM == event.eEventId)
            {
                auto& utterances = pThis->m_utterances;
                auto it = std::find_if(utterances.begin(), utterances.end(),
                    [&](const TtsUtterance& u) { return u.streamNumber == event.ulStreamNum && !u.started; });
                if (it != utterances.end())
                {
                    it->started = true;
                }
            }
            else if (SPEI_END_INPUT_STREAM == event.eEventId)
            {
                // Purged streams that never started send no end, the speaking one does.
                // Only ends of tracked and started streams count.
                auto& utterances = pThis->m_utterances;
                auto it = std::remove_if(utterances.begin(), utterances.end(),
                    [&](const TtsUtterance& u) { return u.streamNumber == event.ulStreamNum && u.started; });
                if (it != utterances.end())
                {
                    utterances.erase(it, utterances.end());
                    if (utterances.empty())
                    {
                        pThis->m_stateEventHandler->Success(flutter::EncodableValue(0));
                    }
                }
            }

            event.Clear();
        }
    }

    inline std::string GetPitchTag(int pitch) {
        return "<pitch absmiddle=\"" + std::to_string(pitch) + "\"/>";
    }

    // We speak with SPF_IS_XML. Escape the text so SAPI says it as-is.
    inline std::wstring EscapeXml(const std::wstring& text) {
        std::wstring escaped;
        escaped.reserve(text.size());

        for (wchar_t c : text)
        {
            switch (c)
            {
            case L'&': escaped += L"&amp;"; break;
            case L'<': escaped += L"&lt;"; break;
            case L'>': escaped += L"&gt;"; break;
            default: escaped += c; break;
            }
        }

        return escaped;
    }

    inline std::string GetSilenceTag(int silenceMs) {
        if (silenceMs > 0)
        {
            return "<silence msec=\"" + std::to_string(silenceMs) + "\"/>";
        }

        return "";
    }

    void Tts::Start(std::string text, std::unique_ptr<TtsOptions> options)
    {
        ThrowIfFailed(CreateVoice());

        // Speaking while paused resumes, as on other platforms.
        auto wasIdle = m_utterances.empty() || m_isPaused;
        // Paused implies queued utterances.
        auto hadUtterances = !m_utterances.empty();

        if (options->mode.compare("flush") == 0)
        {
            // Not SPF_PURGEBEFORESPEAK: pending events of the purged streams must be dropped
            // first, the new utterance may get the stream number of the speaking one.
            // Also resumes when paused.
            Purge(false);
        }

        auto wText = Utf16FromUtf8(text);
        auto prefix = Utf16FromUtf8(GetPitchTag(m_pitch) + GetSilenceTag(options->preSilenceMs));
        auto xml = prefix + EscapeXml(wText) + Utf16FromUtf8(GetSilenceTag(options->postSilenceMs));

        TtsUtterance utterance;
        utterance.text = text;
        utterance.textLength = static_cast<ULONG>(wText.size());
        utterance.textPosition = static_cast<ULONG>(prefix.size());

        auto hr = m_pVoice->Speak(xml.c_str(), SPDF_PRONUNCIATION | SPF_ASYNC | SPF_IS_XML, &utterance.streamNumber);
        if (FAILED(hr))
        {
            // A flush already silenced the previous speech, its stop is due.
            if (hadUtterances && m_utterances.empty())
            {
                m_stateEventHandler->Success(flutter::EncodableValue(0));
            }
            ThrowIfFailed(hr);
        }
        m_utterances.push_back(std::move(utterance));

        if (m_isPaused)
        {
            ThrowIfFailed(m_pVoice->Resume());
            m_isPaused = false;
        }

        if (wasIdle)
        {
            m_stateEventHandler->Success(flutter::EncodableValue(1));
        }
    }

    void Tts::Stop()
    {
        Purge(true);
    }

    void Tts::Purge(bool notify)
    {
        m_utterances.clear();

        if (m_pVoice)
        {
            m_pVoice->Speak(L"", SPF_PURGEBEFORESPEAK, NULL);
            if (m_isPaused)
            {
                m_pVoice->Resume();
                m_isPaused = false;
            }

            // Drop events of the purge, its stream number may be the one of the next utterance.
            CSpEvent event;
            while (event.GetFrom(m_pVoice) == S_OK)
            {
                event.Clear();
            }
        }

        // Ends of purged streams are ignored, they are no longer tracked.
        if (notify)
        {
            m_stateEventHandler->Success(flutter::EncodableValue(0));
        }
    }

    void Tts::Pause()
    {
        // Nothing to pause when idle, as on other platforms.
        if (m_pVoice && !m_isPaused && !m_utterances.empty())
        {
            ThrowIfFailed(m_pVoice->Pause());
            m_isPaused = true;

            m_stateEventHandler->Success(flutter::EncodableValue(2));
        }
    }
    
    void Tts::Resume()
    {
        if (m_pVoice && m_isPaused)
        {
            ThrowIfFailed(m_pVoice->Resume());
            m_isPaused = false;

            m_stateEventHandler->Success(flutter::EncodableValue(1));
        }
    }

    std::string Tts::GetLanguage()
    {
        ThrowIfFailed(CreateVoice());

        CComPtr<ISpObjectToken> cpToken;
        ThrowIfFailed(m_pVoice->GetVoice(&cpToken));

        CComPtr<ISpDataKey> cpAttribKey;
        ThrowIfFailed(cpToken->OpenKey(L"Attributes", &cpAttribKey));

        LPWSTR wValue;
        ThrowIfFailed(cpAttribKey->GetStringValue(L"Language", &wValue));

        auto language = LocaleFromLcid(wValue);
        CoTaskMemFree(wValue);

        return language;
    }

    void Tts::SetLanguage(std::string language)
    {
        if (GetLanguage() == language) { return; }

        auto voices = GetVoicesByLanguage(language);

        // Set first matching voice
        if (!voices.empty())
        {
            SetVoice(voices[0].id);
        }
    }

    // https://learn.microsoft.com/en-us/previous-versions/windows/desktop/ee431801(v=vs.85)#62-category-recognizers
    std::vector<std::string> Tts::GetLanguages()
    {
        std::vector<std::string> languages;

        for (const TtsVoice& voice : GetVoices())
        {
            // Don't duplicate results
            if (std::find(languages.begin(), languages.end(), voice.language) == languages.end()) {
                languages.push_back(voice.language);
            }
        }

        return languages;
    }

    void Tts::SetVoice(std::string voiceId)
    {
        ThrowIfFailed(CreateVoice());

        CComPtr<ISpObjectToken> cpToken;
        // Unknown voice, keep the current one.
        if (FAILED(SpGetTokenFromId(Utf16FromUtf8(voiceId).c_str(), &cpToken))) return;

        ThrowIfFailed(m_pVoice->SetVoice(cpToken));
    }

    std::vector<TtsVoice> Tts::GetVoices()
    {
        std::vector<TtsVoice> voices;

        CComPtr<IEnumSpObjectTokens> cpEnum;
        // Report no voice when the platform has none to enumerate.
        if (FAILED(SpEnumTokens(SPCAT_VOICES, NULL, NULL, &cpEnum))) return voices;

        while (true)
        {
            CComPtr<ISpObjectToken> cpToken;
            if (cpEnum->Next(1, &cpToken, NULL) != S_OK) break;

            TtsVoice voice;

            if (GetVoiceFromToken(cpToken, voice))
            {
                voices.push_back(voice);
            }
        }

        return voices;
    }

    // Reads a voice token. Rejects it when its registration is incomplete.
    bool Tts::GetVoiceFromToken(ISpObjectToken* pToken, TtsVoice& voice)
    {
        LPWSTR wValue;

        // Not the CLSID, which is shared by voices of the same engine.
        if (FAILED(pToken->GetId(&wValue))) return false;
        voice.id = Utf8FromUtf16(wValue);
        CoTaskMemFree(wValue);

        CComPtr<ISpDataKey> cpAttribKey;
        if (FAILED(pToken->OpenKey(L"Attributes", &cpAttribKey))) return false;

        auto hrLanguage = cpAttribKey->GetStringValue(L"Language", &wValue);
        if (SUCCEEDED(hrLanguage))
        {
            voice.language = LocaleFromLcid(wValue);
            CoTaskMemFree(wValue);
        }

        auto hrName = cpAttribKey->GetStringValue(L"Name", &wValue);
        if (SUCCEEDED(hrName))
        {
            voice.name = Utf8FromUtf16(wValue);
            CoTaskMemFree(wValue);
        }

        // Gender is optional. Keep the default when the voice omits it.
        if (SUCCEEDED(cpAttribKey->GetStringValue(L"Gender", &wValue)))
        {
            std::string gender(Utf8FromUtf16(wValue));
            voice.gender = (gender == "Male") ? TtsVoiceGender::male : TtsVoiceGender::female;
            CoTaskMemFree(wValue);
        }

        return SUCCEEDED(hrLanguage) && SUCCEEDED(hrName);
    }

    std::vector<TtsVoice> Tts::GetVoicesByLanguage(std::string language)
    {
        std::vector<TtsVoice> voices;
        auto allVoices = GetVoices();

        for (TtsVoice voice : allVoices)
        {
            if (voice.language == language)
            {
                voices.push_back(voice);
            }
        }

        return voices;
    }

    void Tts::SetPitch(double pitch)
    {
        // Supported values range from -10 to 10. Incoming values are 0 - 2.
        auto fixedPitch = min(max(pitch, 0.0), 2.0);
        auto adjustedPitch = ((fixedPitch - 1) * 20) / 2;

        m_pitch = static_cast<int>(round(adjustedPitch));
    }
    void Tts::SetRate(double rate)
    {
        ThrowIfFailed(CreateVoice());

        // Supported values range from -10 to 10. Incoming values are 0.1 - 10.
        auto fixedRate = min(max(rate, 0.1), 10);
        long adjustedRate = (fixedRate < 1) ? static_cast<long>(-1 / fixedRate) : static_cast<long>(fixedRate);

        ThrowIfFailed(m_pVoice->SetRate(adjustedRate));
    }
    void Tts::SetVolume(double volume)
    {
        ThrowIfFailed(CreateVoice());

        // The default base volume for all voices is 100 (full volume).
        auto adjustedVolume = static_cast<USHORT>(min(max(volume * 100, 0), 100));
        ThrowIfFailed(m_pVoice->SetVolume(adjustedVolume));
    }

    void Tts::Dispose()
    {
        Release(true);
    }

    void Tts::Release(bool notify)
    {
        Purge(notify);

        if (m_pVoice)
        {
            m_pVoice->Release();
            m_pVoice = NULL;
        }

        m_pitch = 0;
        m_isPaused = false;
    }

    HRESULT Tts::CreateVoice()
    {
        if (m_pVoice == NULL)
        {
            HRESULT hr = CoCreateInstance(CLSID_SpVoice, NULL, CLSCTX_ALL, IID_ISpVoice, (void**)&m_pVoice);
            if (FAILED(hr)) return hr;

            // Set the notification type to receive start and end of speech, and word notifications
            auto interest = SPFEI(SPEI_START_INPUT_STREAM) | SPFEI(SPEI_END_INPUT_STREAM) | SPFEI(SPEI_WORD_BOUNDARY);
            hr = m_pVoice->SetInterest(interest, interest);
            if (FAILED(hr)) return hr;

            hr = m_pVoice->SetNotifyCallbackFunction((SPNOTIFYCALLBACK*)Tts::SpeakEndNotifyCallback, (WPARAM)this, 0);
            if (FAILED(hr)) return hr;
        }

        return S_OK;
    }

    void Tts::OnWordBoundary(ULONG streamNumber, ULONG position, ULONG length)
    {
        // Ignore words of purged or stopped utterances.
        auto it = std::find_if(m_utterances.begin(), m_utterances.end(),
            [&](const TtsUtterance& u) { return u.streamNumber == streamNumber && u.started; });
        if (it == m_utterances.end()) return;

        // Ignore words out of the text, if any.
        if (position < it->textPosition) return;

        auto start = min(position - it->textPosition, it->textLength);
        auto end = min(start + length, it->textLength);

        if (start >= end) return;

        m_progressEventHandler->Success(EncodableValue(EncodableMap{
            {EncodableValue("text"), EncodableValue(it->text)},
            {EncodableValue("start"), EncodableValue(static_cast<int32_t>(start))},
            {EncodableValue("end"), EncodableValue(static_cast<int32_t>(end))},
        }));
    }

    void Tts::ThrowIfFailed(HRESULT code)
    {
        if (FAILED(code))
        {
            throw code;
        }
    }

}
