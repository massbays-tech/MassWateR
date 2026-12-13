#' Load external file from remote source, fail gracefully
#'
#' @param remote_file URL of the external file
#'
#' @return The external file as an RData object
#' @export
#'
#' @examples
#' # fails gracefully
#' utilMWRhttpgrace('http://httpbin.org/status/404')
#' \donttest{
#' # imports data or fails gracefully
#' fl <- 'https://github.com/massbays-tech/MassWateRdata/raw/main/data/streamsMWR.RData'
#' utilMWRhttpgrace(fl)
#' }
utilMWRhttpgrace <- function(remote_file){

  # First check internet connection
  if (!curl::has_internet()) {
    message("No internet connection.")
    return(invisible(NULL))
  }

  # Then try for timeout problems, http errors are checked below
  req <- httr2::request(remote_file) %>%
    httr2::req_timeout(10) %>%
    httr2::req_error(is_error = function(resp) FALSE)
  resp <- tryCatch(
    httr2::req_perform(req),
    error = function(e) e,
    warning = function(w) w
  )
  if (inherits(resp, 'condition')) {
    msg <- conditionMessage(resp)
    if (inherits(resp$parent, 'condition'))
      msg <- conditionMessage(resp$parent)
    message(gsub("\\s*\\n\\s*", " ", trimws(msg)))
    return(invisible(NULL))
  }

  # Then stop if status > 400
  if (httr2::resp_is_error(resp)) {
    message(httr2::resp_status_desc(resp), " (HTTP ", httr2::resp_status(resp), ").")
    return(invisible(NULL))
  }

  # load if clean, from the response already downloaded
  tmp <- tempfile(fileext = '.RData')
  on.exit(unlink(tmp), add = TRUE)
  writeBin(httr2::resp_body_raw(resp), tmp)

  env <- new.env()
  load(tmp, envir = env)

  out <- get(gsub('\\.RData$', '', basename(httr2::resp_url(resp))), envir = env)

  return(out)

}
