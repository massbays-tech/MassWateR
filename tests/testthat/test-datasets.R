test_that("Checking package functions refer to package datasets with MassWateR::", {
  
  # bare references to paramsMWR or thresholdMWR only work if MassWateR is attached with library(),
  # so they fail when another package imports MassWateR without attaching it
  datnms <- c('paramsMWR', 'thresholdMWR')
  
  # find dataset names used as variables, skipping the right side of pkg::name
  findbare <- function(x){
    if(is.name(x))
      return(as.character(x) %in% datnms)
    if(is.call(x)){
      if(identical(x[[1]], as.name('::')) || identical(x[[1]], as.name(':::')))
        return(FALSE)
      return(any(vapply(as.list(x), findbare, logical(1))))
    }
    if(is.pairlist(x) || is.list(x))
      return(any(vapply(as.list(x), findbare, logical(1))))
    FALSE
  }
  
  ns <- asNamespace('MassWateR')
  fns <- Filter(function(nm) is.function(get(nm, envir = ns)), ls(ns, all.names = TRUE))
  result <- Filter(function(nm) findbare(body(get(nm, envir = ns))), fns)
  
  expect_identical(result, character(0))
  
})
