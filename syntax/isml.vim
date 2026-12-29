if exists('b:current_syntax')
  finish
endif
runtime! syntax/html.vim
syn case ignore
syn match ismlTagName +\<is\%([a-z0-9_-]\+\|ml:[a-z0-9_-]\+\)\>+ contained
syn cluster htmlTagNameCluster add=ismlTagName
syn match ismlAttribute +\<\h[\w-]*\ze\_s*=+ containedin=htmlTag contained
syn region ismlExpression start=+\${+ end=+}+ containedin=htmlString,htmlValue,htmlTag
syn region ismlComment matchgroup=ismlTagName start=+<iscomment\_s*>+ end=+</iscomment\_s*>+ keepend contains=@Spell
syn region ismlScript matchgroup=ismlTagName start=+<isscript\_s*>+ end=+</isscript\_s*>+ keepend contains=@htmlJavaScript
hi def link ismlTagName Keyword
hi def link ismlAttribute Type
hi def link ismlExpression PreProc
hi def link ismlComment Comment
let b:current_syntax = 'isml'
