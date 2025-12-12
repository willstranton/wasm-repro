load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load(":type_matchers.bzl", "matches_number", "matches_datetime")

def _matches_number_test(ctx):
  env = unittest.begin(ctx)
  asserts.equals(env, (True, 1, {}), matches_number("1", 0))
  return unittest.end(env)

matches_number_test = unittest.make(_matches_number_test)

def _matches_datetime_test(ctx):
  env = unittest.begin(ctx)
  asserts.equals(env, matches_datetime("1988-10-27t23:12:12+23:00", 0),
                 (True, 25, {"year": "1988",
                             "month": "10",
                             "day": "27",
                             "hour": "23",
                             "minute": "12",
                             "sec": "12",
                             "offset_sign": "+",
                             "offset_hour": "23",
                             "offset_minute": "00"}))
  return unittest.end(env)

matches_datetime_test = unittest.make(_matches_datetime_test)

def type_matchers_test_suite(name):
  unittest.suite(
    name,
    matches_number_test,
    matches_datetime_test,
  )
