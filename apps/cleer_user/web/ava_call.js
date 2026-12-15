// Talk to Ava: a live voice call from the browser to the voice agent. The Dart side (lib/ui/support/ava_call_web.dart)
// asks the Cleer server for the address and settings, then calls window.cleerAvaCall.start. Nothing here knows any
// sign-in detail: the address it is handed already carries a short-lived pass.
(function () {
  'use strict';
  let call = null;

  const b64 = (buf) => {
    const bytes = new Uint8Array(buf);
    let s = '';
    for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    return btoa(s);
  };
  const fromB64 = (text) => {
    const s = atob(text), bytes = new Uint8Array(s.length);
    for (let i = 0; i < s.length; i++) bytes[i] = s.charCodeAt(i);
    return new Int16Array(bytes.buffer, 0, bytes.length >> 1);
  };

  function stop(reason) {
    const c = call;
    if (!c) return;
    call = null;
    try { c.ws && c.ws.close(); } catch (_) { /* already closed */ }
    try { c.stream && !c.borrowed && c.stream.getTracks().forEach((t) => t.stop()); } catch (_) { /* gone */ }
    try { c.ctx && c.ctx.close(); } catch (_) { /* gone */ }
    c.tell('ended', reason || 'done');
  }

  async function start(opts) {
    stop('replaced');
    const c = { playing: [], next: 0, tell: (type, data) => { try { opts.onEvent(type, data == null ? '' : String(data)); } catch (_) { /* the screen is gone */ } } };
    call = c;
    const mine = () => call === c;
    try {
      const Ctx = window.AudioContext || window.webkitAudioContext;
      if (!Ctx || !window.AudioWorkletNode || !navigator.mediaDevices) throw new Error('unsupported');
      c.tell('state', 'connecting');
      c.borrowed = !!opts.stream;
      c.stream = opts.stream || await navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true, channelCount: 1 } });
      if (!mine()) { c.borrowed || c.stream.getTracks().forEach((t) => t.stop()); return; }
      c.ctx = new Ctx({ sampleRate: 24000 });
      await c.ctx.resume();
      await c.ctx.audioWorklet.addModule('ava_call_worklet.js');
      if (!mine()) return;
      const mic = new AudioWorkletNode(c.ctx, 'ava-mic');
      const quiet = c.ctx.createGain();
      quiet.gain.value = 0; // the microphone is sent, never played back
      c.ctx.createMediaStreamSource(c.stream).connect(mic).connect(quiet).connect(c.ctx.destination);

      const ws = c.ws = new WebSocket(opts.url);
      const send = (event) => { if (ws.readyState === 1) ws.send(JSON.stringify(event)); };
      let ready = false;
      mic.port.onmessage = (m) => { if (ready && mine()) send({ type: 'input_audio_buffer.append', audio: b64(m.data) }); };

      const hush = () => {
        for (const s of c.playing) { try { s.stop(); } catch (_) { /* finished */ } }
        c.playing = [];
        c.next = 0;
      };
      const play = (pcm) => {
        const buffer = c.ctx.createBuffer(1, pcm.length, 24000), data = buffer.getChannelData(0);
        for (let i = 0; i < pcm.length; i++) data[i] = pcm[i] / 32768;
        const source = c.ctx.createBufferSource();
        source.buffer = buffer;
        source.connect(c.ctx.destination);
        c.next = Math.max(c.next, c.ctx.currentTime + 0.05);
        source.start(c.next);
        c.next += buffer.duration;
        c.playing.push(source);
        if (c.playing.length === 1) c.tell('state', 'speaking');
        source.onended = () => {
          c.playing = c.playing.filter((s) => s !== source);
          if (!c.playing.length && mine()) c.tell('state', 'listening');
        };
      };

      ws.onmessage = async (m) => {
        if (!mine() || typeof m.data !== 'string') return;
        let e;
        try { e = JSON.parse(m.data); } catch (_) { return; }
        switch (e.type) {
          case 'session.created':
            send({ type: 'session.update', session: opts.session });
            ready = true;
            c.tell('state', 'listening');
            break;
          case 'input_audio_buffer.speech_started': hush(); c.tell('state', 'hearing'); break;
          case 'conversation.item.input_audio_transcription.completed': if (e.transcript) c.tell('you', e.transcript); break;
          case 'response.output_audio.delta': if (e.delta) play(fromB64(e.delta)); break;
          case 'response.output_audio_transcript.done': if (e.transcript) c.tell('ava', e.transcript); break;
          case 'response.function_call_arguments.done': {
            c.tell('state', 'checking');
            let result = { output: 'This lookup failed. Say you could not check.' };
            try { result = JSON.parse(await opts.runTool(String(e.name || ''), String(e.arguments || '{}'))); } catch (_) { /* said above */ }
            if (!mine()) return;
            if (result.action) c.tell('action', result.action);
            send({ type: 'conversation.item.create', item: { type: 'function_call_output', call_id: e.call_id, output: String(result.output || '') } });
            send({ type: 'response.create' });
            break;
          }
          case 'error': c.tell('problem', (e.error && e.error.code) || 'error'); break;
        }
      };
      ws.onerror = () => { if (mine()) stop('connection'); };
      ws.onclose = () => { if (mine()) stop(ready ? 'closed' : 'connection'); };
    } catch (err) {
      if (!mine()) return;
      const name = (err && err.name) || '';
      stop(name === 'NotAllowedError' || name === 'SecurityError' ? 'mic-blocked' : name === 'NotFoundError' ? 'no-mic' : (err && err.message) === 'unsupported' ? 'unsupported' : 'failed');
    }
  }

  window.cleerAvaCall = {
    supported: () => !!((window.AudioContext || window.webkitAudioContext) && window.AudioWorkletNode && navigator.mediaDevices && window.WebSocket),
    start, stop: () => stop('hung-up'),
  };
})();
