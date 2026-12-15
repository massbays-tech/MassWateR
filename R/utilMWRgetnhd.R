#' Query NHD data from an ArcGIS REST service
#'
#' Query NHD data from an ArcGIS REST service
#'
#' @param id numeric for the layer ID to query, one or more of 6 (flowlines), 9 (areas large scale), or 12 (waterbodies large scale)
#' @param bbox list for the bounding box defined with elements xmin, ymin, xmax, ymax in EPSG:4326 coordinates
#' @param dLevel character string for the desired visibility level, one of "high", "medium", or "low", see details
#' @param quiet logical, if FALSE progress messages are printed to the console
#' @param timeout numeric for the number of seconds to wait for each request before it fails
#' @param max_tries numeric for the most attempts made for each request that fails with a temporary server error
#'
#' @details Function returns NHD spatial features from the ArcGIS REST service at <https://hydro.nationalmap.gov/arcgis/rest/services/nhd/MapServer>.  The function allows querying specific layers (flowlines, areas, waterbodies) within a defined bounding box and SQL filtering.
#'
#' The \code{dLevel} argument defines the level of detail in the retrieved data.  For \code{id = 6}, the visibilityFilter attribute is used to determine the detail level. If dLevel is "low", features with visibilityFilter >= 1,000,000 are returned; if "medium", features with visibilityFilter >= 500,000; and if "high", features >= 250,000 are returned. For \code{id = 12}, the SHAPE_Area attribute is used. If dLevel is "low", features with SHAPE_Area >= 300,000 are returned; if "medium", features with SHAPE_Area >= 85,000; and if "high", features with SHAPE_Area >= 10,000 are returned.  No additional filtering based on detail level is applied if \code{id = 9}.
#'
#' Requests for more than one layer are sent at the same time. A request that fails with a temporary server error (status 429, 500, 502, 503, or 504) is tried again after a short wait, up to \code{max_tries} attempts. A request that takes longer than \code{timeout} seconds fails without trying again, because a slow query is likely to be slow again. See \code{\link{utilMWRnhdresp}} for details.
#'
#' Results are kept in memory for the rest of the R session so that later requests for the same area do not query the service again.  A cached result is used if it has the same layer, the same or a higher detail level, and its bounding box covers the requested bounding box.  The cached features are then filtered to the requested detail level and clipped to the requested bounding box.  For example, after a request with \code{dLevel = "high"}, requests for \code{"medium"} or \code{"low"} in the same area use the cached result.  The ten most recently used results are kept.  Requests that fail are not cached.  Use \code{options(MassWateR.cache = FALSE)} to turn off the cache.
#'
#' @return An sf geometry object containing the queried NHD features if \code{id} is one layer, or a list of these named by layer ID if \code{id} has more than one layer.
#' @export
#'
#' @examples
#' # Define bounding box (EPSG:4326)
#' bbox <- data.frame(
#'    x = c(-71.65734, -71.39113),
#'    y = c(42.26945, 42.46594)
#'  )
#' bbox <- sf::st_as_sf(bbox, coords = c("x", "y"), crs = 4326)
#' bbox <- sf::st_bbox(bbox)
#'
#' \dontrun{
#' flowlines <- utilMWRgetnhd(
#'   id = 6,
#'   bbox = bbox,
#'   dLevel = 'low'
#' )
#'
#' area <- utilMWRgetnhd(
#'   id = 9,
#'   bbox = bbox,
#'   dLevel = 'low'
#' )
#'
#' waterbody <- utilMWRgetnhd(
#'   id = 12,
#'   bbox = bbox,
#'   dLevel = 'low'
#' )
#'
#' # all three layers at once, returned as a list named by layer ID
#' all <- utilMWRgetnhd(
#'   id = c(6, 9, 12),
#'   bbox = bbox,
#'   dLevel = 'low'
#' )
#' }
utilMWRgetnhd <- function(id, bbox, dLevel, quiet = TRUE, timeout = 120, max_tries = 3){

  id <- unique(as.character(id))
  chk <- id %in% c('6', '9', '12') # 6 flowlines, 9 areas (large scale), 12 waterbodies (large scale)
  if(length(id) == 0 || !all(chk))
    stop("id must be one or more of 6, 9, or 12")

  idlab <- c('6' = 'streams/flowlines', '9' = 'rivers/areas', '12' = 'ponds/waterbodies')

  # clip features to the bounding box, attributes are the same for each part
  bbsfc <- sf::st_as_sfc(bbox, crs = 4326)
  clipbb <- function(x){
    if(NROW(x) == 0)
      return(x)
    x %>%
      sf::st_make_valid() %>%
      sf::st_intersection(bbsfc) %>%
      suppressWarnings() %>%
      sf::st_make_valid()
  }

  # layers with cached features that cover the bounding box, at the same or a
  # higher detail level
  bb <- as.numeric(bbox[c('xmin', 'ymin', 'xmax', 'ymax')])
  cached <- stats::setNames(lapply(id, utilMWRcachenhdget, dLevel = dLevel, bb = bb), id)
  idqry <- id[sapply(cached, is.null)]

  if(!quiet){
    for(i in setdiff(id, idqry))
      message("Using cached NHD layer ID ", idlab[[i]], " with detail level '", dLevel, "'",
              ifelse(cached[[i]]$dLevel != dLevel, paste0(" from detail level '", cached[[i]]$dLevel, "'"), ""))
    for(i in idqry)
      message("Querying NHD layer ID ", idlab[[i]], " with detail level '", dLevel, "'...")
  }

  # transform bbox to EPSG:3857
  geometry <- bbox %>%
    sf::st_transform(crs = 3857) %>%
    as.character() %>%
    paste0(collapse = ',')

  # query url
  base_url <- "https://hydro.nationalmap.gov/arcgis/rest/services/nhd/MapServer"

  record_count <- 2000  # Request 2000 at a time (API max)

  # request for one page of one layer
  nhdreq <- function(i, offset){

    # setup clause, out fields
    clause <- "1=1"
    outfields <- "OBJECTID" # have to return at least one field for 9
    thr <- utilMWRnhdthr(i, dLevel)
    if(i == '6'){
      outfields <- thr$field
      clause <- paste0("fcode IN (46006, 55800) AND ", thr$field, " >= ", format(thr$value, scientific = FALSE))
    }

    if(i == '12'){
      outfields <- thr$field
      clause <- paste0("ftype IN (390, 493) AND ", thr$field, " >= ", format(thr$value, scientific = FALSE))
    }

    httr2::request(paste0(base_url, "/", i, "/query")) %>%
      httr2::req_url_query(
        geometry = geometry,
        geometryType = "esriGeometryEnvelope",
        inSR = "3857",
        spatialRel = "esriSpatialRelIntersects",
        where = clause,
        outFields = outfields,
        returnGeometry = "true",
        outSR = "4326",
        resultType = "tile",
        resultOffset = offset,
        resultRecordCount = record_count,
        f = "geojson"
      ) %>%
      httr2::req_timeout(timeout) %>%
      httr2::req_error(is_error = function(resp) FALSE)

  }

  # one job per page of each layer, all layers start at the first page
  jobs <- lapply(idqry, function(i) list(id = i, offset = 0, tries = 1))
  all_features <- stats::setNames(vector('list', length(id)), id)

  while(length(jobs) > 0){

    reqs <- lapply(jobs, function(j) nhdreq(j$id, j$offset))
    resps <- httr2::req_perform_parallel(reqs, on_error = 'continue', progress = FALSE)

    nextjobs <- list()
    retry <- FALSE
    for(k in seq_along(jobs)){

      j <- jobs[[k]]
      chk <- utilMWRnhdresp(resps[[k]])

      # try again after a temporary server error
      if(chk$status == 'retry' && j$tries < max_tries){
        if(!quiet)
          message("\t", idlab[[j$id]], ": ", chk$msg, ", trying again")
        j$tries <- j$tries + 1
        nextjobs <- c(nextjobs, list(j))
        retry <- TRUE
        next
      }

      if(chk$status != 'ok')
        stop(paste0("\tRequest for NHD ", idlab[[j$id]], " failed", ifelse(j$tries > 1, paste(" after", j$tries, "attempts"), ""), ": ", chk$msg))

      # output as sf
      features <- sf::st_read(chk$content, quiet = TRUE)

      # Check if we got any features
      if(nrow(features) == 0)
        next

      all_features[[j$id]] <- c(all_features[[j$id]], list(features))
      if(!quiet)
        message("\t", idlab[[j$id]], ": retrieved ", nrow(features), " features (offset: ", j$offset, ")")

      # If we got as many features as requested, there may be another page
      if(nrow(features) == record_count)
        nextjobs <- c(nextjobs, list(list(id = j$id, offset = j$offset + record_count, tries = 1)))

    }

    jobs <- nextjobs

    # wait longer before trying again, otherwise a small delay to be respectful to the API
    if(length(jobs) > 0)
      Sys.sleep(ifelse(retry, 2 ^ (max(sapply(jobs, `[[`, "tries")) - 1), 0.5))

  }

  # Combine all features for each layer
  out <- lapply(id, function(i){

    # cached features, filtered if from a higher detail level and clipped if
    # they cover a larger area
    if(!is.null(cached[[i]])){
      out <- cached[[i]]$geom
      thr <- utilMWRnhdthr(i, dLevel)
      if(cached[[i]]$dLevel != dLevel && !is.null(thr) && nrow(out) > 0)
        out <- out[out[[thr$field]] >= thr$value, ]
      if(!identical(cached[[i]]$bb, bb))
        out <- clipbb(out)
      return(sf::st_geometry(out))
    }

    feats <- all_features[[i]]

    if (length(feats) > 0) {
      out <- do.call(rbind, feats)
      if(!quiet)
        message("\t", idlab[[i]], ": total features retrieved: ", nrow(out))

      # keep the field for the detail level so the cache can serve lower levels
      thr <- utilMWRnhdthr(i, dLevel)
      fld <- character(0)
      if(!is.null(thr)){
        names(out)[tolower(names(out)) == tolower(thr$field)] <- thr$field
        fld <- intersect(thr$field, names(out))
      }
      out <- out[, fld] %>%
        clipbb()
    } else {
      out <- sf::st_sf(geometry = sf::st_sfc(crs = 4326))
      if(!quiet)
        message("\t", idlab[[i]], ": no features found")
    }

    utilMWRcachenhdset(i, dLevel, bb, out)

    sf::st_geometry(out)

  })
  names(out) <- id

  if(length(id) == 1)
    out <- out[[1]]

  return(out)

}
