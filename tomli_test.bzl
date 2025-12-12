load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load(":tomli.bzl", "loads")

def _loads_test(ctx):
  env = unittest.begin(ctx)
  # This is the example TOML from https://toml.io/en/
  # Starlark doesn't have text blocks, so this is in an array that's joined.
  example_toml = [
    "# This is a TOML document",
    "",
    'title = "TOML Example"',
    "",
    "[owner]",
    'name = "Tom Preston-Werner"',
    "dob = 1979-05-27T07:32:00-08:00",
    "",
    "[database]",
    "enabled = true",
    "ports = [ 8000, 8001, 8002 ]",
    'data = [ ["delta", "phi"], [3.14] ]',
    "temp_targets = { cpu = 79.5, case = 72.0 }",
    "",
    "[servers]",
    "",
    "[servers.alpha]",
    'ip = "10.0.0.1"',
    'role = "frontend"',
    "",
    "[servers.beta]",
    'ip = "10.0.0.2"',
    'role = "backend"',
  ]
  s = "\n".join(example_toml)

  asserts.equals(
    env, loads(s),
    {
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
    })
  return unittest.end(env)

loads_test = unittest.make(_loads_test)


def tomli_test_suite(name):
  unittest.suite(
    name,
    loads_test,

  )
