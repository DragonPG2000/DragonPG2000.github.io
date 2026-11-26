param(
  [string]$UserId = "206651661",
  [string]$ProfileSlug = "206651661-sunil-kumar-narayanan",
  [string]$OutputPath = "data\books.json"
)

$ErrorActionPreference = "Stop"

function Decode-Text([string]$s) {
  if ([string]::IsNullOrWhiteSpace($s)) { return "" }
  $t = [System.Net.WebUtility]::HtmlDecode($s)
  return ($t -replace '<[^>]+>', '' -replace '\s+', ' ').Trim()
}

function Fetch-GoodreadsWidgetShelf([string]$uid, [string]$shelf, [int]$widgetId, [int]$limit = 100) {
  $url = "https://www.goodreads.com/review/custom_widget/${uid}.Books?cover_position=left&cover_size=medium&num_books=${limit}&order=d&shelf=${shelf}&show_author=1&show_cover=1&show_rating=1&show_review=1&show_tags=1&show_title=1&sort=date_read&widget_id=${widgetId}"
  Write-Host "Fetching Goodreads shelf '$shelf'..."
  $resp = Invoke-WebRequest -Uri $url -UseBasicParsing -Headers @{ "User-Agent" = "Mozilla/5.0" }
  $raw = $resp.Content

  # Extract the JS string inside var widget_code = '...'
  $m = [regex]::Match($raw, "var\s+widget_code\s*=\s*'([\s\S]*?)'\s*\r?\n")
  if (-not $m.Success) { return @() }
  $html = $m.Groups[1].Value -replace '\\/', '/' -replace '\\"', '"' -replace "\\'", "'" -replace '\\n', "`n"

  $blocks = [regex]::Split($html, '<div class="gr_custom_each_container_\d+">') | Select-Object -Skip 1
  $books = @()
  foreach ($blk in $blocks) {
    $titleM = [regex]::Match($blk, '<div class="gr_custom_title_\d+">\s*<a[^>]*href="([^"]+)"[^>]*>([\s\S]*?)</a>')
    if (-not $titleM.Success) { continue }
    $link = $titleM.Groups[1].Value -replace '\?utm_medium=.*$', ''
    $title = Decode-Text $titleM.Groups[2].Value

    $authorM = [regex]::Match($blk, '<div class="gr_custom_author_\d+">[\s\S]*?<a[^>]*>([\s\S]*?)</a>')
    $author = if ($authorM.Success) { Decode-Text $authorM.Groups[1].Value } else { "" }

    $coverM = [regex]::Match($blk, '<div class="gr_custom_book_container_\d+">[\s\S]*?<img[^>]*src="([^"]+)"')
    $cover = if ($coverM.Success) { $coverM.Groups[1].Value } else { "" }
    if ($cover -match 'nophoto') { $cover = "" }
    # Upgrade Goodreads thumbnail to full-resolution cover
    $cover = $cover -replace '\._S[XY]\d+_(\.[a-zA-Z]+)$', '$1'

    $rating = ([regex]::Matches($blk, 'gr_flat_red_star_active\.png')).Count

    $shelves = @()
    $tagsM = [regex]::Match($blk, '<div class="gr_custom_tags_\d+">([\s\S]*?)</div>')
    if ($tagsM.Success) {
      $tagText = (Decode-Text $tagsM.Groups[1].Value) -replace '^tagged:\s*', ''
      $shelves = @($tagText.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notin @('read','currently-reading','to-read') })
    }

    $review = ""
    $revM = [regex]::Match($blk, '<div class="gr_custom_review_\d+">([\s\S]*?)</div>')
    if ($revM.Success) { $review = Decode-Text $revM.Groups[1].Value }

    $books += [ordered]@{
      title    = $title
      author   = $author
      cover    = $cover
      rating   = $rating
      dateRead = ""
      shelves  = $shelves
      review   = $review
      link     = $link
    }
  }
  return $books
}

$data = [ordered]@{
  isDemo           = $false
  goodreadsUserId  = $UserId
  profileUrl       = "https://www.goodreads.com/user/show/$ProfileSlug"
  lastSynced       = (Get-Date).ToString("yyyy-MM-dd")
  currentlyReading = @(Fetch-GoodreadsWidgetShelf -uid $UserId -shelf "currently-reading" -widgetId 17101 -limit 20)
  read             = @(Fetch-GoodreadsWidgetShelf -uid $UserId -shelf "read" -widgetId 17102 -limit 100)
  toRead           = @(Fetch-GoodreadsWidgetShelf -uid $UserId -shelf "to-read" -widgetId 17103 -limit 50)
}

$json = $data | ConvertTo-Json -Depth 6
$targetDir = (Resolve-Path (Split-Path $OutputPath -Parent)).Path
$targetFile = Join-Path $targetDir (Split-Path $OutputPath -Leaf)
[System.IO.File]::WriteAllText($targetFile, $json, [System.Text.UTF8Encoding]::new($false))
Write-Host "Synced $($data.currentlyReading.Count) reading, $($data.read.Count) read, $($data.toRead.Count) to-read -> $targetFile"
