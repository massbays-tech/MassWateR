
# Helper function to create mock bbox
create_mock_bbox <- function() {
  bbox <- structure(
    c(xmin = -71.65734, ymin = 42.26945, xmax = -71.39113, ymax = 42.46594),
    class = "bbox",
    crs = sf::st_crs(4326)  # Use sf::st_crs() to create a proper CRS object
  )
  return(bbox)
}

# Helper function to create mock sf object
create_mock_sf <- function(n_features = 10) {
  sf::st_sf(
    visibilityFilter = rep(1000000, n_features),
    geometry = sf::st_sfc(lapply(1:n_features, function(i) {
      sf::st_point(c(-71.6 + i*0.0001, 42.3 + i*0.0001))
    }), crs = 4326)
  )
}

# Helper functions for mock responses, one per request sent
ok_resp <- function() httr2::response(status_code = 200, body = charToRaw("mock_geojson"))
status_resp <- function(status) httr2::response(status_code = status)
perform_returns <- function(...) {
  out <- list(...)
  function(reqs, ...) out[seq_along(reqs)]
}

# decoded url for a request
req_url <- function(req) utils::URLdecode(req$url)

test_that("Layer 6 with low dLevel and pagination works", {
  bbox <- create_mock_bbox()

  # Mock first page (2000 features), second page (500 features)
  perform <- mockery::mock(list(ok_resp()), list(ok_resp()))
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mockery::mock(create_mock_sf(2000), create_mock_sf(500), cycle = FALSE))
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  result <- suppressMessages(utilMWRgetnhd(id = 6, bbox = bbox, dLevel = "low", quiet = FALSE))

  expect_s3_class(result, "sfc")
  mockery::expect_called(perform, 2)
  expect_match(req_url(mockery::mock_args(perform)[[1]][[1]][[1]]), "resultOffset=0&", fixed = TRUE)
  expect_match(req_url(mockery::mock_args(perform)[[2]][[1]][[1]]), "resultOffset=2000&", fixed = TRUE)
})

test_that("Requests use the detail level, layer, and timeout", {
  bbox <- create_mock_bbox()

  chk <- list(
    list(id = 6, dLevel = "low", where = "visibilityFilter >= 1000000"),
    list(id = 6, dLevel = "medium", where = "visibilityFilter >= 500000"),
    list(id = 6, dLevel = "high", where = "visibilityFilter >= 250000"),
    list(id = 9, dLevel = "low", where = "where=1=1"),
    list(id = 12, dLevel = "low", where = "SHAPE_Area >= 300000"),
    list(id = 12, dLevel = "medium", where = "SHAPE_Area >= 85000"),
    list(id = 12, dLevel = "high", where = "SHAPE_Area >= 10000")
  )

  for(x in chk){
    perform <- mockery::mock(list(ok_resp()))
    mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
    mockery::stub(utilMWRgetnhd, 'sf::st_read', create_mock_sf(10))

    result <- utilMWRgetnhd(id = x$id, bbox = bbox, dLevel = x$dLevel)
    expect_s3_class(result, "sfc")

    req <- mockery::mock_args(perform)[[1]][[1]][[1]]
    url <- req_url(req)
    expect_match(url, paste0("/MapServer/", x$id, "/query"), fixed = TRUE)
    expect_match(url, x$where, fixed = TRUE)
    expect_equal(req$options$timeout_ms, 120000)
  }
})

test_that("Multiple layers are requested at the same time and returned as a named list", {
  bbox <- create_mock_bbox()

  perform <- mockery::mock(list(ok_resp(), ok_resp(), ok_resp()))
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', create_mock_sf(10))

  result <- utilMWRgetnhd(id = c(6, 9, 12), bbox = bbox, dLevel = "medium")

  expect_type(result, "list")
  expect_named(result, c("6", "9", "12"))
  expect_true(all(sapply(result, inherits, "sfc")))
  mockery::expect_called(perform, 1)
  expect_length(mockery::mock_args(perform)[[1]][[1]], 3)
})

test_that("Temporary server errors are tried again", {
  bbox <- create_mock_bbox()

  arcerr <- httr2::response(status_code = 200, body = charToRaw('{"error":{"code":504,"message":"Your request has timed out.","details":[]}}'))
  perform <- mockery::mock(list(status_resp(504), arcerr), list(ok_resp(), ok_resp()))
  sleep <- mockery::mock(NULL)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', create_mock_sf(10))
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', sleep)

  expect_message(
    result <- utilMWRgetnhd(id = c(6, 12), bbox = bbox, dLevel = "low", quiet = FALSE),
    "Request failed with status: 504, trying again"
  )

  expect_named(result, c("6", "12"))
  mockery::expect_called(perform, 2)
  expect_length(mockery::mock_args(perform)[[2]][[1]], 2)
  expect_equal(mockery::mock_args(sleep)[[1]][[1]], 2)
})

test_that("Requests that time out fail without trying again", {
  bbox <- create_mock_bbox()

  timeout <- structure(
    class = c("httr2_failure", "httr2_error", "rlang_error", "error", "condition"),
    list(message = "Failed to perform HTTP request.", call = NULL,
         parent = simpleError("Timeout was reached [hydro.nationalmap.gov]: Operation timed out after 120002 milliseconds with 0 bytes received"))
  )
  perform <- mockery::mock(list(ok_resp(), timeout), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', create_mock_sf(10))
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  expect_error(
    utilMWRgetnhd(id = c(6, 12), bbox = bbox, dLevel = "low"),
    "Request for NHD ponds/waterbodies failed: Timeout was reached"
  )
  mockery::expect_called(perform, 1)
})

test_that("Only layers that failed are tried again", {
  bbox <- create_mock_bbox()

  perform <- mockery::mock(list(ok_resp(), status_resp(503)), list(ok_resp()))
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', create_mock_sf(10))
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  result <- utilMWRgetnhd(id = c(6, 12), bbox = bbox, dLevel = "low")

  mockery::expect_called(perform, 2)
  retried <- mockery::mock_args(perform)[[2]][[1]]
  expect_length(retried, 1)
  expect_match(req_url(retried[[1]]), "/MapServer/12/query", fixed = TRUE)
})

test_that("API error throws error after max_tries attempts", {
  bbox <- create_mock_bbox()

  perform <- mockery::mock(list(status_resp(500)), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  expect_error(
    utilMWRgetnhd(id = 6, bbox = bbox, dLevel = "low"),
    "failed after 3 attempts: Request failed with status: 500"
  )
  mockery::expect_called(perform, 3)
})

test_that("API error that is not temporary throws error without trying again", {
  bbox <- create_mock_bbox()

  perform <- mockery::mock(list(status_resp(400)), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  expect_error(
    utilMWRgetnhd(id = 6, bbox = bbox, dLevel = "low"),
    "Request failed with status: 400"
  )
  mockery::expect_called(perform, 1)
})

test_that("Invalid layer id throws error", {
  expect_error(
    utilMWRgetnhd(id = 7, bbox = create_mock_bbox(), dLevel = "low"),
    "id must be one or more of 6, 9, or 12"
  )
})

test_that("Empty results return empty sf object", {
  bbox <- create_mock_bbox()
  empty_sf <- sf::st_sf(geometry = sf::st_sfc(crs = 4326))

  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform_returns(ok_resp()))
  mockery::stub(utilMWRgetnhd, 'sf::st_read', empty_sf)
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  result <- utilMWRgetnhd(id = 6, bbox = bbox, dLevel = "low")

  expect_s3_class(result, "sfc")
  expect_null(nrow(result))
})

test_that("Pagination messages are displayed when quiet = FALSE", {
  bbox <- create_mock_bbox()

  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform_returns(ok_resp()))
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mockery::mock(create_mock_sf(2000), create_mock_sf(500), cycle = FALSE))
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  expect_message(
    utilMWRgetnhd(id = 6, bbox = bbox, dLevel = "low", quiet = FALSE),
    "retrieved.*features"
  )
})

test_that("Empty results with quiet = FALSE shows message", {
  bbox <- create_mock_bbox()
  empty_sf <- sf::st_sf(geometry = sf::st_sfc(crs = 4326))

  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform_returns(ok_resp()))
  mockery::stub(utilMWRgetnhd, 'sf::st_read', empty_sf)
  mockery::stub(utilMWRgetnhd, 'Sys.sleep', NULL)

  expect_message(
    utilMWRgetnhd(id = 6, bbox = bbox, dLevel = "low", quiet = FALSE),
    "no features found"
  )
})
