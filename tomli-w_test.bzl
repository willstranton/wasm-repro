load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load(":tomli-w.bzl", "dumps")

def _dumps_test(ctx):
  env = unittest.begin(ctx)
  toml_obj = {
    "title": "TOML Example",
    "owner": {
      "name": "Tom Preston-Werner",
      "dob": "1979-05-27T07:32:00-08:00"
    },
    "database": {
      "enabled": True,
      "ports": [8000, 8001, 8002],
      "data": [["delta", "phi"], [3.14]],
      "temp_targets": {
        "cpu": 79.5,
        "case": 72.0
      }
    },
    "servers": {
      "alpha": {
        "ip": "10.0.0.1",
        "role": "frontend"
      },
      "beta": {
        "ip": "10.0.0.2",
        "role": "backend"
      }
    }
  }

  # Starlark doesn't have text blocks, so this is in an array that's joined.
  example_toml = [
    'title = "TOML Example"',
    "",
    "[owner]",
    'name = "Tom Preston-Werner"',
    'dob = "1979-05-27T07:32:00-08:00"',
    "",
    "[database]",
    "enabled = true",
    "ports = [",
    "    8000,",
    "    8001,",
    "    8002,",
    "]",
    "data = [",
    "    [",
    '        "delta",',
    '        "phi",',
    "    ],",
    "    [",
    "        3.14,",
    "    ],",
    "]",
    "",
    "[database.temp_targets]",
    "cpu = 79.5",
    "case = 72.0",
    "",
    "[servers.alpha]",
    'ip = "10.0.0.1"',
    'role = "frontend"',
    "",
    "[servers.beta]",
    'ip = "10.0.0.2"',
    'role = "backend"',
    "",
  ]
  s = "\n".join(example_toml)
  asserts.equals(env, dumps(toml_obj), s)

  return unittest.end(env)

dumps_test = unittest.make(_dumps_test)


def tomliw_test_suite(name):
  unittest.suite(
    name,
    dumps_test,
  )
