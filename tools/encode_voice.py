import sys
import wave
from pathlib import Path

import lameenc


def encode(path):
    with wave.open(str(path), "rb") as source:
        if source.getsampwidth() != 2 or source.getcomptype() != "NONE":
            raise ValueError("Expected uncompressed signed 16-bit PCM speech")
        encoder = lameenc.Encoder()
        encoder.set_bit_rate(96)
        encoder.set_in_sample_rate(source.getframerate())
        encoder.set_channels(source.getnchannels())
        encoder.set_quality(2)
        audio = encoder.encode(source.readframes(source.getnframes())) + encoder.flush()
    if not audio:
        raise ValueError("Speech encoder produced no audio")
    path.with_suffix(".mp3").write_bytes(audio)


if __name__ == "__main__":
    encode(Path(sys.argv[1]))
