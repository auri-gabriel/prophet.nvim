if exists('b:current_syntax')
  finish
endif
runtime! syntax/javascript.vim
syn keyword dwscriptKeyword importPackage importClass
hi def link dwscriptKeyword Keyword
let b:current_syntax = 'dwscript'
