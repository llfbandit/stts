#include <deque>
#include <iostream>
#include <string>
#include <vector>
#include "../event_stream_handler.h"
#include "tts_options.h"

#include <sapi.h>
#pragma warning(disable:4996)
#include <sphelper.h>
#pragma warning(default: 4996)

namespace stts {

	enum TtsVoiceGender {
		unspecified,
		male,
		female
	};

	struct TtsVoice {
		std::string id;
		std::string language;
		bool languageInstalled = true;
		std::string name;
		bool networkRequired = false;
		TtsVoiceGender gender = unspecified;
	};

	// Text given to Start(), spoken as XML.
	struct TtsUtterance {
		ULONG streamNumber = 0;
		std::string text;
		// UTF-16 length of the text.
		ULONG textLength = 0;
		// Position of the text in the input. SAPI counts tags before it, entities count as one character.
		ULONG textPosition = 0;
		// SAPI numbers streams from 1 again after a purge. Events of the purged speech
		// come before the start of the new stream, so these only count once started.
		bool started = false;
	};

	class Tts
	{
	public:
		Tts(EventStreamHandler* stateEventHandler, EventStreamHandler* progressEventHandler);
		~Tts();

		bool IsSupported();

		void Start(std::string text, std::unique_ptr<TtsOptions> options);
		void Stop();
		void Pause();
		void Resume();
		void Dispose();

		std::string GetLanguage();
		void SetLanguage(std::string language);
		std::vector<std::string> GetLanguages();

		void SetVoice(std::string voiceId);
		std::vector<TtsVoice> GetVoices();
		std::vector<TtsVoice> GetVoicesByLanguage(std::string language);

		void SetPitch(double pitch);
		void SetRate(double rate);
		void SetVolume(double volume);

		static void SpeakEndNotifyCallback(WPARAM wParam, LPARAM lParam);

	private:
		ISpVoice* m_pVoice;
		int m_pitch;
		bool m_isPaused;
		std::deque<TtsUtterance> m_utterances;

		EventStreamHandler* m_stateEventHandler;
		EventStreamHandler* m_progressEventHandler;

		void OnWordBoundary(ULONG streamNumber, ULONG position, ULONG length);
		// Stops and releases the voice. Sends the stop state when [notify].
		void Release(bool notify);
		// Stops all utterances. Sends the stop state when [notify].
		void Purge(bool notify);

		HRESULT CreateVoice();
		bool GetVoiceFromToken(ISpObjectToken* pToken, TtsVoice& voice);
		void ThrowIfFailed(HRESULT code);
	};

}
