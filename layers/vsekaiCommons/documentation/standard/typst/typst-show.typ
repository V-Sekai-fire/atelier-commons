#show: docs.with(
$if(title)$
  title: [$title$],
$endif$
$if(subtitle)$
  subtitle: [$subtitle$],
$endif$
$if(edition)$
  edition: [$edition$],
$endif$
$if(lang)$
  lang: "$lang$",
$endif$
$if(section-numbering)$
  section-numbering: "$section-numbering$",
$endif$
)
