#' Check a response from the NHD ArcGIS REST service
#'
#' Check a response from the NHD ArcGIS REST service
#'
#' @param resp an \code{httr2} response, or an error object if the request did not complete
#'
#' @details Used internally by \code{\link{utilMWRgetnhd}} to decide if a request succeeded, should be tried again, or failed.  Responses with status 429, 500, 502, 503, or 504, and responses with status 200 that contain one of these codes in an ArcGIS error message, are temporary server errors that are tried again.  ArcGIS services can report errors with status 200 and an error message in the body.  Requests that did not complete, such as those that reached the time limit, are not tried again because a slow query is likely to be slow again.
#'
#' @return A list with elements \code{status} (one of \code{"ok"}, \code{"retry"}, or \code{"fail"}), \code{msg} describing a problem, and \code{content} with the response body as text if \code{status} is \code{"ok"}.
#'
#' @export
#'
#' @examples
#' resp <- httr2::response(status_code = 504)
#' utilMWRnhdresp(resp)
utilMWRnhdresp <- function(resp){

  transient <- c(429, 500, 502, 503, 504)

  # requests that did not complete, use the underlying reason if available (e.g., "Timeout was reached")
  if(inherits(resp, 'error')){
    msg <- conditionMessage(resp)
    if(inherits(resp$parent, 'condition'))
      msg <- conditionMessage(resp$parent)
    return(list(status = "fail", msg = gsub("\\s*\\n\\s*", " ", trimws(msg)), content = NULL))
  }

  status <- httr2::resp_status(resp)
  if(status != 200)
    return(list(status = ifelse(status %in% transient, 'retry', 'fail'), msg = paste("Request failed with status:", status), content = NULL))

  content <- httr2::resp_body_string(resp, encoding = "UTF-8")

  # ArcGIS errors returned with status 200
  if(grepl('^\\s*\\{\\s*"error"', content)){
    code <- regmatches(content, regexpr('"code"\\s*:\\s*[0-9]+', content))
    code <- suppressWarnings(as.numeric(gsub('[^0-9]', '', code)))
    errmsg <- regmatches(content, regexpr('"message"\\s*:\\s*"[^"]*"', content))
    errmsg <- gsub('^"message"\\s*:\\s*"|"$', '', errmsg)
    msg <- paste0("Request failed with ArcGIS error", ifelse(length(code) == 1, paste0(" ", code), ""), ifelse(length(errmsg) == 1, paste0(": ", errmsg), ""))
    return(list(status = ifelse(isTRUE(code %in% transient), 'retry', 'fail'), msg = msg, content = NULL))
  }

  list(status = 'ok', msg = '', content = content)

}
