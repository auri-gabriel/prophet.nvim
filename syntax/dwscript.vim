if exists('b:current_syntax')
  finish
endif
syn keyword dwscriptKeyword var function if else for while return try catch throw
syn match dwscriptComment +//.*$+ contains=dwscriptTodo
syn match dwscriptComment +/\*.*\*/+ contains=dwscriptTodo
syn keyword dwscriptTodo TODO FIXME contained
syn region dwscriptString start=+['"]+ skip=+\\.+ end=+['"]+
syn match dwscriptNumber +\<\d\+\(?:\.\d\+\)\?\>+
hi def link dwscriptKeyword Keyword
hi def link dwscriptComment Comment
hi def link dwscriptTodo Todo
hi def link dwscriptString String
hi def link dwscriptNumber Number
let b:current_syntax = 'dwscript'
