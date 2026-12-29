if exists('b:current_syntax')
  finish
endif
syn include @ISMLHTML syntax/html.vim
syn region ismlTag start=+<isml:+ end=+>+ contains=ismlTagName,ismlAttribute
syn region ismlTag start=+</isml:+ end=+>+ contains=ismlTagName
syn match ismlTagName +\<isml:\w\++ contained
syn match ismlAttribute +\<\w\+\s*=+ contained
syn region ismlExpression start=+\${+ end=+}+ contains=javascriptString,jsNumber
hi def link ismlTag Statement
hi def link ismlTagName Keyword
hi def link ismlAttribute Type
hi def link ismlExpression PreProc
let b:current_syntax = 'isml'
