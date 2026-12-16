from pathlib import Path
import runpy
import unittest

validate = runpy.run_path(str(Path(__file__).resolve().parents[1] / "scripts/nemotron-server.py"))["validate"]


class Decision(unittest.TestCase):
    def test_request_validation(self):
        request = dict(
            state={"message": "Study"}, questions={"fit": {"type": "noul", "instructions": "Relevant?"}}
        )
        self.assertEqual(validate(request), "state_sees_own_question")
        request["read_kwargs"] = {"decision_attention_layout": "state_sees_no_questions"}
        self.assertEqual(validate(request), "state_sees_no_questions")
        for bad in [
            dict(request, state="a" * 901),
            dict(request, questions={}),
            dict(request, questions={"x": {"type": "noul"}}),
            dict(request, read_kwargs={"decision_attention_layout": "state_sees_all_questions"}),
        ]:
            with self.assertRaises(ValueError):
                validate(bad)
