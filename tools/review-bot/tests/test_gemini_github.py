import jwt
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

from review_bot.gemini import GeminiAi
from review_bot.github import app_jwt


class FakeModels:
    def __init__(self):
        self.calls: list[str] = []

    def generate_content(self, model, contents, config):
        self.calls.append(model)
        if model == "first":
            raise RuntimeError("429")

        class Res:
            text = '{"summary": "ok", "findings": []}'

        return Res()


class FakeClient:
    def __init__(self):
        self.models = FakeModels()


def test_gemini_falls_back_to_next_model():
    ai = GeminiAi("", ("first", "second"))
    ai._client = FakeClient()
    res = ai.review("system", "prompt")
    assert res.summary == "ok"
    assert ai._client.models.calls == ["first", "second"]


def test_app_jwt_is_backdated_and_short_lived():
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    pem = key.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()
    token = app_jwt("123", pem, now=1_000_000)
    claims = jwt.decode(
        token, key.public_key(), algorithms=["RS256"], options={"verify_exp": False}
    )
    assert claims == {"iat": 999_940, "exp": 1_000_480, "iss": "123"}
