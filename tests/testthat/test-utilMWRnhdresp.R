
# mock responses
ok_resp <- function() httr2::response(status_code = 200, body = charToRaw("mock_geojson"))
status_resp <- function(status) httr2::response(status_code = status)
arcresp <- function(body) httr2::response(status_code = 200, body = charToRaw(body))

test_that("Checking successful responses", {
  result <- utilMWRnhdresp(ok_resp())
  expect_equal(result$status, "ok")
  expect_equal(result$content, "mock_geojson")
})

test_that("Checking temporary server errors are tried again", {
  for(status in c(429, 500, 502, 503, 504))
    expect_equal(utilMWRnhdresp(status_resp(status))$status, "retry")
})

test_that("Checking other server errors fail", {
  result <- utilMWRnhdresp(status_resp(400))
  expect_equal(result$status, "fail")
  expect_equal(result$msg, "Request failed with status: 400")
  expect_equal(utilMWRnhdresp(status_resp(404))$status, "fail")
})

test_that("Checking requests that did not complete fail with the underlying reason", {
  timeout <- structure(
    class = c("httr2_failure", "httr2_error", "rlang_error", "error", "condition"),
    list(message = "Failed to perform HTTP request.", call = NULL,
         parent = simpleError("Timeout was reached [hydro.nationalmap.gov]: Operation timed out after 120002 milliseconds with 0 bytes received"))
  )
  result <- utilMWRnhdresp(timeout)
  expect_equal(result$status, "fail")
  expect_match(result$msg, "^Timeout was reached")

  # without an underlying reason
  noparent <- simpleError("Failed to perform HTTP request.")
  expect_equal(utilMWRnhdresp(noparent)$msg, "Failed to perform HTTP request.")
})

test_that("Checking ArcGIS errors returned with status 200", {
  result <- utilMWRnhdresp(arcresp('{"error":{"code":504,"message":"Your request has timed out.","details":[]}}'))
  expect_equal(result$status, "retry")
  expect_equal(result$msg, "Request failed with ArcGIS error 504: Your request has timed out.")
  expect_equal(utilMWRnhdresp(arcresp('{"error":{"code":400,"message":"Invalid query","details":[]}}'))$status, "fail")
  expect_equal(utilMWRnhdresp(arcresp('{"error":{"message":"Unknown"}}'))$status, "fail")
})
