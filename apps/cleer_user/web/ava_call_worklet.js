// Talk to Ava: turns the microphone into 24 kHz 16-bit mono, the format the voice agent takes, in 100 ms pieces.
class AvaMic extends AudioWorkletProcessor {
  constructor() {
    super();
    this.step = sampleRate / 24000; // >1 when the device records faster than 24 kHz
    this.at = 0;
    this.out = new Int16Array(2400);
    this.n = 0;
  }
  process(inputs) {
    const input = inputs[0] && inputs[0][0];
    if (!input) return true;
    // Linear resample: good enough for speech and cheap on a phone.
    while (this.at < input.length) {
      const i = Math.floor(this.at), f = this.at - i;
      const s = input[i] + ((i + 1 < input.length ? input[i + 1] : input[i]) - input[i]) * f;
      this.out[this.n++] = Math.max(-32768, Math.min(32767, Math.round(s * 32767)));
      if (this.n === this.out.length) {
        this.port.postMessage(this.out.buffer.slice(0));
        this.n = 0;
      }
      this.at += this.step;
    }
    this.at -= input.length;
    return true;
  }
}
registerProcessor('ava-mic', AvaMic);
