
# turn on an empty cache for one test
local_cache <- function(env = parent.frame()){
  op <- options(MassWateR.cache = TRUE)
  utilMWRcacheclear()
  do.call(on.exit, list(substitute({
    utilMWRcacheclear()
    options(op)
  }, list(op = op)), add = TRUE), envir = env)
}

mock_bbox <- function(xmin = -71.65734, ymin = 42.26945, xmax = -71.39113, ymax = 42.46594){
  structure(
    c(xmin = xmin, ymin = ymin, xmax = xmax, ymax = ymax),
    class = "bbox",
    crs = sf::st_crs(4326)
  )
}

# points spread across the mock bbox
mock_pts <- function(){
  sf::st_sf(
    visibilityFilter = 1000000,
    geometry = sf::st_sfc(lapply(seq(-71.64, -71.40, length.out = 20), function(x) {
      sf::st_point(c(x, 42.3))
    }), crs = 4326)
  )
}

ok_resp <- function() httr2::response(status_code = 200, body = charToRaw("mock_geojson"))

test_that("NHD results are reused for the same or a smaller area", {
  local_cache()

  perform <- mockery::mock(list(ok_resp(), ok_resp()), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mock_pts())

  first <- utilMWRgetnhd(id = c(6, 12), bbox = mock_bbox(), dLevel = "low")
  mockery::expect_called(perform, 1)

  # same area
  msgs <- capture_messages(
    again <- utilMWRgetnhd(id = c(6, 12), bbox = mock_bbox(), dLevel = "low", quiet = FALSE)
  )
  expect_match(msgs, "Using cached NHD layer ID streams/flowlines", all = FALSE)
  expect_match(msgs, "Using cached NHD layer ID ponds/waterbodies", all = FALSE)
  mockery::expect_called(perform, 1)
  expect_equal(again, first)

  # smaller area inside the first, features are clipped to it
  small <- utilMWRgetnhd(id = 6, bbox = mock_bbox(xmax = -71.5), dLevel = "low")
  mockery::expect_called(perform, 1)
  expect_lt(length(small), length(first[['6']]))
  expect_true(all(sf::st_coordinates(small)[, 'X'] <= -71.5))
})

test_that("NHD results are requested again for a larger area, another detail level, or a new layer", {
  local_cache()

  perform <- mockery::mock(list(ok_resp()), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mock_pts())

  utilMWRgetnhd(id = 6, bbox = mock_bbox(), dLevel = "low")
  utilMWRgetnhd(id = 6, bbox = mock_bbox(xmax = -71.3), dLevel = "low")
  mockery::expect_called(perform, 2)

  utilMWRgetnhd(id = 6, bbox = mock_bbox(), dLevel = "high")
  mockery::expect_called(perform, 3)

  # only the layer that is not cached is requested
  utilMWRgetnhd(id = c(6, 12), bbox = mock_bbox(), dLevel = "low")
  mockery::expect_called(perform, 4)
  reqs <- mockery::mock_args(perform)[[4]][[1]]
  expect_length(reqs, 1)
  expect_match(utils::URLdecode(reqs[[1]]$url), "/MapServer/12/query", fixed = TRUE)
})

test_that("NHD requests that fail are not cached", {
  local_cache()

  perform <- mockery::mock(list(httr2::response(status_code = 400)), list(ok_resp()))
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mock_pts())

  expect_error(utilMWRgetnhd(id = 6, bbox = mock_bbox(), dLevel = "low"))
  expect_length(mwrcache$nhd, 0)

  utilMWRgetnhd(id = 6, bbox = mock_bbox(), dLevel = "low")
  mockery::expect_called(perform, 2)
  expect_length(mwrcache$nhd, 1)
})

test_that("NHD cache keeps the most recently used results and drops covered ones", {
  local_cache()

  geom <- sf::st_sfc(crs = 4326)
  for(i in 1:12)
    utilMWRcachenhdset('6', 'low', c(i, 0, i + 0.5, 1), geom)
  expect_length(mwrcache$nhd, 10)
  expect_null(utilMWRcachenhdget('6', 'low', c(1, 0, 1.5, 1)))

  # using an old result keeps it when another is added
  expect_false(is.null(utilMWRcachenhdget('6', 'low', c(3, 0, 3.5, 1))))
  utilMWRcachenhdset('6', 'low', c(20, 0, 21, 1), geom)
  expect_false(is.null(utilMWRcachenhdget('6', 'low', c(3, 0, 3.5, 1))))
  expect_null(utilMWRcachenhdget('6', 'low', c(4, 0, 4.5, 1)))

  # a larger area replaces the ones inside it
  utilMWRcachenhdset('6', 'low', c(0, -1, 30, 2), geom)
  expect_length(mwrcache$nhd, 1)
})

test_that("NHD cache is not used when turned off", {
  local_cache()
  options(MassWateR.cache = FALSE)

  perform <- mockery::mock(list(ok_resp()), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mock_pts())

  utilMWRgetnhd(id = 6, bbox = mock_bbox(), dLevel = "low")
  utilMWRgetnhd(id = 6, bbox = mock_bbox(), dLevel = "low")
  mockery::expect_called(perform, 2)
  expect_length(mwrcache$nhd, 0)
})

test_that("GitHub water layers are downloaded once", {
  local_cache()

  mock_layer <- sf::st_sf(
    dLevel = 'low',
    geometry = sf::st_sfc(sf::st_linestring(matrix(c(190000, 900000, 200000, 910000), ncol = 2, byrow = TRUE)), crs = 26986)
  )
  grace <- mockery::mock(mock_layer, cycle = TRUE)
  mockery::stub(anlzMWRmap, 'utilMWRhttpgrace', grace)

  for(param in c('DO', 'TP'))
    anlzMWRmap(res = tst$resdat, param = param, acc = tst$accdat, sit = tst$sitdat, warn = FALSE, addwater = 'medium', useapi = FALSE)
  mockery::expect_called(grace, 3)

  # a failed download is not cached
  utilMWRcacheclear()
  grace <- mockery::mock(NULL, mock_layer, mock_layer, mock_layer, mock_layer)
  mockery::stub(anlzMWRmap, 'utilMWRhttpgrace', grace)
  try(anlzMWRmap(res = tst$resdat, param = 'DO', acc = tst$accdat, sit = tst$sitdat, warn = FALSE, addwater = 'medium', useapi = FALSE), silent = TRUE)
  expect_false('streamsMWR' %in% names(mwrcache$github))
})

test_that("NHD water features are requested for all selected sites and cropped to the map", {

  bbs <- list()
  mockery::stub(anlzMWRmap, 'utilMWRgetnhd', function(id, bbox, dLevel, quiet) {
    bbs[[length(bbs) + 1]] <<- bbox
    ln <- sf::st_sfc(sf::st_linestring(matrix(bbox[c('xmin', 'ymin', 'xmax', 'ymax')], ncol = 2, byrow = TRUE)), crs = 4326)
    list('6' = ln, '9' = ln, '12' = ln)
  })

  # E.coli is only measured at three sites, so its map is smaller than the area of all sites
  m <- anlzMWRmap(res = tst$resdat, param = 'E.coli', acc = tst$accdat, sit = tst$sitdat, warn = FALSE, addwater = 'medium', useapi = TRUE)
  m2 <- anlzMWRmap(res = tst$resdat, param = 'DO', acc = tst$accdat, sit = tst$sitdat, warn = FALSE, addwater = 'medium', useapi = TRUE)
  expect_equal(bbs[[1]], bbs[[2]])

  # streams layer is cropped to the map extent, inside the requested area
  water <- sf::st_bbox(m$layers[[1]]$data)
  expect_lt(water[['xmax']] - water[['xmin']], bbs[[1]][['xmax']] - bbs[[1]][['xmin']])

  # only the selected sites
  sites <- c('ABT-026', 'ABT-062')
  anlzMWRmap(res = tst$resdat, param = 'DO', acc = tst$accdat, sit = tst$sitdat, site = sites, warn = FALSE, addwater = 'medium', useapi = TRUE)
  sel <- tst$sitdat[tst$sitdat$`Monitoring Location ID` %in% sites, ]
  expect_true(bbs[[3]][['xmin']] < min(sel$`Monitoring Location Longitude`))
  expect_true(bbs[[3]][['xmax']] > max(sel$`Monitoring Location Longitude`))
  expect_lt(bbs[[3]][['xmax']] - bbs[[3]][['xmin']], bbs[[1]][['xmax']] - bbs[[1]][['xmin']])
})

# points with detail level fields, ten each at the low, medium, and high thresholds,
# field names differ in case from the API fields
mock_lvls <- function(){
  sf::st_sf(
    visibilityfilter = rep(c(1000000, 500000, 250000), each = 10),
    Shape_Area = rep(c(300000, 85000, 10000), each = 10),
    geometry = sf::st_sfc(lapply(seq(-71.64, -71.40, length.out = 30), function(x) {
      sf::st_point(c(x, 42.3))
    }), crs = 4326)
  )
}

test_that("NHD results at a higher detail level are filtered for a lower level", {
  local_cache()

  perform <- mockery::mock(list(ok_resp(), ok_resp(), ok_resp()), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mock_lvls())

  high <- utilMWRgetnhd(id = c(6, 9, 12), bbox = mock_bbox(), dLevel = "high")
  mockery::expect_called(perform, 1)
  expect_equal(lengths(high), c('6' = 30, '9' = 30, '12' = 30))

  msgs <- capture_messages(
    medium <- utilMWRgetnhd(id = c(6, 9, 12), bbox = mock_bbox(), dLevel = "medium", quiet = FALSE)
  )
  expect_match(msgs, "streams/flowlines with detail level 'medium' from detail level 'high'", all = FALSE)
  low <- utilMWRgetnhd(id = c(6, 9, 12), bbox = mock_bbox(), dLevel = "low")
  mockery::expect_called(perform, 1)

  # layer 9 has no detail filter
  expect_equal(lengths(medium), c('6' = 20, '9' = 30, '12' = 20))
  expect_equal(lengths(low), c('6' = 10, '9' = 30, '12' = 10))
  expect_true(all(sf::st_coordinates(low[['6']])[, 'X'] <= -71.56))

  # lower level in a smaller area
  small <- utilMWRgetnhd(id = 6, bbox = mock_bbox(xmax = -71.6), dLevel = "low")
  mockery::expect_called(perform, 1)
  expect_true(length(small) > 0 && length(small) < 10)
})

test_that("NHD results at a lower detail level are not used for a higher level, except layer 9", {
  local_cache()

  perform <- mockery::mock(list(ok_resp(), ok_resp()), list(ok_resp()), cycle = TRUE)
  mockery::stub(utilMWRgetnhd, 'httr2::req_perform_parallel', perform)
  mockery::stub(utilMWRgetnhd, 'sf::st_read', mock_lvls())

  utilMWRgetnhd(id = c(6, 9), bbox = mock_bbox(), dLevel = "low")
  utilMWRgetnhd(id = c(6, 9), bbox = mock_bbox(), dLevel = "high")
  mockery::expect_called(perform, 2)
  reqs <- mockery::mock_args(perform)[[2]][[1]]
  expect_length(reqs, 1)
  expect_match(utils::URLdecode(reqs[[1]]$url), "/MapServer/6/query", fixed = TRUE)
})

test_that("NHD results at a higher detail level replace lower levels they cover", {
  local_cache()

  geom <- mock_lvls()[, 'visibilityfilter']
  names(geom)[1] <- 'visibilityFilter'
  utilMWRcachenhdset('6', 'low', c(0, 0, 1, 1), geom)
  utilMWRcachenhdset('6', 'high', c(0, 0, 2, 2), geom)
  expect_length(mwrcache$nhd, 1)

  # a lower level does not replace a higher one
  utilMWRcachenhdset('6', 'low', c(0, 0, 3, 3), geom)
  expect_length(mwrcache$nhd, 2)

  # without the detail field a higher level is only used for the same level
  utilMWRcacheclear()
  utilMWRcachenhdset('12', 'high', c(0, 0, 1, 1), geom)
  expect_null(utilMWRcachenhdget('12', 'low', c(0, 0, 1, 1)))
  expect_false(is.null(utilMWRcachenhdget('12', 'high', c(0, 0, 1, 1))))
})
