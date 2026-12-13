# Check a response from the NHD ArcGIS REST service

Check a response from the NHD ArcGIS REST service

## Usage

``` r
utilMWRnhdresp(resp)
```

## Arguments

- resp:

  an `httr2` response, or an error object if the request did not
  complete

## Value

A list with elements `status` (one of `"ok"`, `"retry"`, or `"fail"`),
`msg` describing a problem, and `content` with the response body as text
if `status` is `"ok"`.

## Details

Used internally by
[`utilMWRgetnhd`](https://massbays-tech.github.io/MassWateR/reference/utilMWRgetnhd.md)
to decide if a request succeeded, should be tried again, or failed.
Responses with status 429, 500, 502, 503, or 504, and responses with
status 200 that contain one of these codes in an ArcGIS error message,
are temporary server errors that are tried again. ArcGIS services can
report errors with status 200 and an error message in the body. Requests
that did not complete, such as those that reached the time limit, are
not tried again because a slow query is likely to be slow again.

## Examples

``` r
resp <- httr2::response(status_code = 504)
utilMWRnhdresp(resp)
#> $status
#> [1] "retry"
#> 
#> $msg
#> [1] "Request failed with status: 504"
#> 
#> $content
#> NULL
#> 
```
