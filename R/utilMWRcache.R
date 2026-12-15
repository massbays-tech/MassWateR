#' Cache for water features
#'
#' In-memory cache for water features used by \code{\link{anlzMWRmap}} and \code{\link{utilMWRgetnhd}}
#'
#' @details The cache keeps the full water feature layers from the \code{MassWateRdata} GitHub repository after they are first downloaded, and the most recent results from the NHD ArcGIS REST service.  A cached NHD result is used for a new request if it has the same layer, the same or a higher detail level, and its bounding box covers the new bounding box.  The cached features are then filtered to the requested detail level and cropped to the new bounding box.  At most \code{maxnhd} NHD results are kept and the result used least recently is dropped first.
#'
#' The cache lasts for the R session.  Use \code{options(MassWateR.cache = FALSE)} to turn it off.
#'
#' @noRd
mwrcache <- new.env(parent = emptyenv())
mwrcache$github <- list()
mwrcache$nhd <- list()
mwrcache$tick <- 0

# TRUE if the cache is used
utilMWRcacheon <- function() isTRUE(getOption('MassWateR.cache', TRUE))

# empty the cache
utilMWRcacheclear <- function(){
  mwrcache$github <- list()
  mwrcache$nhd <- list()
  mwrcache$tick <- 0
  invisible(NULL)
}

# cached NHD features for layer id and detail level whose bounding box covers bb,
# bb is numeric xmin, ymin, xmax, ymax in EPSG 4326, returns a list with the
# cached bb, geom, and dLevel, NULL if none
utilMWRcachenhdget <- function(id, dLevel, bb){

  if(!utilMWRcacheon())
    return(NULL)

  cvr <- vapply(mwrcache$nhd, function(x){
    utilMWRnhdserves(x, id, dLevel) &&
      x$bb[1] <= bb[1] && x$bb[2] <= bb[2] && x$bb[3] >= bb[3] && x$bb[4] >= bb[4]
  }, logical(1))
  if(!any(cvr))
    return(NULL)

  # smallest cached area that covers the request, then the lowest detail level
  area <- vapply(mwrcache$nhd, function(x) (x$bb[3] - x$bb[1]) * (x$bb[4] - x$bb[2]), numeric(1))
  lvl <- vapply(mwrcache$nhd, function(x) utilMWRnhdlvl(x$dLevel), numeric(1))
  i <- which(cvr)[order(area[cvr], lvl[cvr])[1]]

  mwrcache$tick <- mwrcache$tick + 1
  mwrcache$nhd[[i]]$used <- mwrcache$tick

  mwrcache$nhd[[i]][c('bb', 'geom', 'dLevel')]

}

# add NHD features for layer id and detail level with bounding box bb, geom is
# an sf object with the field for the detail level from utilMWRnhdthr
utilMWRcachenhdset <- function(id, dLevel, bb, geom, maxnhd = 10){

  if(!utilMWRcacheon())
    return(invisible(NULL))

  new <- list(id = id, dLevel = dLevel, bb = bb, geom = geom)

  # drop entries that the new one covers
  cvd <- vapply(mwrcache$nhd, function(x){
    utilMWRnhdserves(new, x$id, x$dLevel) &&
      x$bb[1] >= bb[1] && x$bb[2] >= bb[2] && x$bb[3] <= bb[3] && x$bb[4] <= bb[4]
  }, logical(1))
  nhd <- mwrcache$nhd[!cvd]

  mwrcache$tick <- mwrcache$tick + 1
  new$used <- mwrcache$tick
  nhd <- c(nhd, list(new))

  # keep the most recently used
  if(length(nhd) > maxnhd){
    used <- vapply(nhd, `[[`, numeric(1), 'used')
    nhd <- nhd[order(used, decreasing = TRUE)[seq_len(maxnhd)]]
  }

  mwrcache$nhd <- nhd

  invisible(NULL)

}

# detail level as a number, higher has more features
utilMWRnhdlvl <- function(dLevel){
  lvl <- match(dLevel, c('low', 'medium'))
  ifelse(is.na(lvl), 3, lvl)
}

# TRUE if cache entry x can serve layer id at detail level dLevel, which is
# the same level, or a higher level that can be filtered to dLevel by the
# field from utilMWRnhdthr, layer 9 has no detail filter so any level serves
utilMWRnhdserves <- function(x, id, dLevel){

  if(x$id != id)
    return(FALSE)
  if(x$dLevel == dLevel || id == '9')
    return(TRUE)
  if(utilMWRnhdlvl(x$dLevel) < utilMWRnhdlvl(dLevel))
    return(FALSE)

  thr <- utilMWRnhdthr(id, dLevel)
  NROW(x$geom) == 0 || (!is.null(thr) && thr$field %in% names(x$geom))

}

# field and minimum value for the NHD detail level of layer id, NULL for
# layer 9 that has no detail filter
utilMWRnhdthr <- function(id, dLevel){
  lvl <- utilMWRnhdlvl(dLevel)
  switch(as.character(id),
    '6' = list(field = 'visibilityFilter', value = c(1000000, 500000, 250000)[lvl]),
    '12' = list(field = 'SHAPE_Area', value = c(300000, 85000, 10000)[lvl]),
    NULL
  )
}
