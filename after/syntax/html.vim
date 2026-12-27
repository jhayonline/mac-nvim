if !get(b:, 'yuwai_project', 0) | finish | endif

" Keep Neovim's HTML filetype and parser, with Yuwai template tokens added.
syntax match yuwaiInterpolationDelimiter /[{}]/
syntax match yuwaiDirective /<\/?\%(script\|slot\)\>/ containedin=ALL
syntax match yuwaiServerType /type=["']server["']/ containedin=ALL
syntax match yuwaiGlobal /\<page\.\%(title\|notice\|params\|request\|session\|loading\|go\|listen\|send\|on\|emit\|cache\)\>/ containedin=ALL
syntax match yuwaiRaw /\<raw\ze\s*(/ containedin=ALL

highlight default link yuwaiInterpolationDelimiter Delimiter
highlight default link yuwaiDirective Statement
highlight default link yuwaiServerType Type
highlight default link yuwaiGlobal Identifier
highlight default link yuwaiRaw Function
