test_that("Checking 404 message", {
  expect_message(utilMWRhttpgrace('http://httpbin.org/status/404'))
})

test_that("Checking sf output",{
  fl <- 'https://github.com/massbays-tech/MassWateRdata/raw/main/data/streamsMWR.RData'
  resp <- utilMWRhttpgrace(fl)
  expect_s3_class(resp, 'sf')
})

test_that("Checking no internet message", {
  mockery::stub(utilMWRhttpgrace, "curl::has_internet", FALSE)
  expect_message(out <- utilMWRhttpgrace('https://example.com/testMWR.RData'), 'No internet connection.')
  expect_null(out)
})

test_that("Checking timeout or request error message", {
  mockery::stub(utilMWRhttpgrace, "curl::has_internet", TRUE)
  mockery::stub(utilMWRhttpgrace, "httr2::req_perform", function(...) stop('Timeout was reached'))
  expect_message(out <- utilMWRhttpgrace('https://example.com/testMWR.RData'), 'Timeout was reached')
  expect_null(out)
})

test_that("Checking timeout message uses the underlying reason", {
  failure <- structure(
    class = c("httr2_failure", "httr2_error", "rlang_error", "error", "condition"),
    list(message = "Failed to perform HTTP request.", call = NULL,
         parent = simpleError("Timeout was reached [github.com]: Operation timed out after 10002 milliseconds"))
  )
  mockery::stub(utilMWRhttpgrace, "curl::has_internet", TRUE)
  mockery::stub(utilMWRhttpgrace, "httr2::req_perform", function(...) stop(failure))
  expect_message(out <- utilMWRhttpgrace('https://example.com/testMWR.RData'), '^Timeout was reached')
  expect_null(out)
})

test_that("Checking http error message", {
  mockery::stub(utilMWRhttpgrace, "curl::has_internet", TRUE)
  mockery::stub(utilMWRhttpgrace, "httr2::req_perform", httr2::response(status_code = 404L, url = 'https://example.com/testMWR.RData'))
  expect_message(out <- utilMWRhttpgrace('https://example.com/testMWR.RData'), 'Not Found \\(HTTP 404\\)')
  expect_null(out)
})

# fake httr2 response holding an RData file with object testMWR
fake_response <- function(){
  testMWR <- data.frame(x = 1:3)
  fl <- tempfile(fileext = '.RData')
  save(testMWR, file = fl)
  on.exit(unlink(fl))
  httr2::response(
    status_code = 200L,
    url = 'https://example.com/testMWR.RData',
    body = readBin(fl, 'raw', file.size(fl))
  )
}

test_that("Checking object loaded from downloaded response", {
  resp <- fake_response()
  mockery::stub(utilMWRhttpgrace, "curl::has_internet", TRUE)
  mockery::stub(utilMWRhttpgrace, "httr2::req_perform", resp)
  out <- utilMWRhttpgrace('https://example.com/testMWR.RData')
  expect_equal(out, data.frame(x = 1:3))
})

test_that("Checking no connections or temporary files are left behind", {
  resp <- fake_response()
  mockery::stub(utilMWRhttpgrace, "curl::has_internet", TRUE)
  mockery::stub(utilMWRhttpgrace, "httr2::req_perform", resp)
  ncon <- nrow(showConnections(all = TRUE))
  tmps <- list.files(tempdir(), pattern = '\\.RData$')
  for(i in 1:3) utilMWRhttpgrace('https://example.com/testMWR.RData')
  expect_equal(nrow(showConnections(all = TRUE)), ncon)
  expect_equal(list.files(tempdir(), pattern = '\\.RData$'), tmps)
})
