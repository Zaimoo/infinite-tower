"""Module alias forwarding `python3 -m tools.econ_model` to `tools/econ-model/`."""
from pathlib import Path
import importlib.util
import sys

_target = Path(__file__).resolve().parent.parent / "econ-model"
_spec = importlib.util.spec_from_file_location("econ_model_impl", _target / "run.py")
assert _spec and _spec.loader
_mod = importlib.util.module_from_spec(_spec)
sys.modules["econ_model_impl"] = _mod
_spec.loader.exec_module(_mod)
main = _mod.main
run_all = _mod.run_all
