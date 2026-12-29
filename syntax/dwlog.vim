if exists('b:current_syntax')
  finish
endif

syntax case ignore
syntax keyword dwlogError ERROR FATAL SEVERE
syntax keyword dwlogWarning WARN WARNING
syntax keyword dwlogInfo INFO NOTICE
syntax keyword dwlogDebug DEBUG TRACE
syntax match dwlogTimestamp /\[[^]]\{-} GMT\]/
syntax match dwlogLocation /\v\/?[[:alnum:]_.-]+\/cartridge\/[[:alnum:]_.\/-]+[:#]\d+(:\d+)?/
syntax match dwlogException /\<\w\+Exception\>/

highlight default link dwlogError ErrorMsg
highlight default link dwlogWarning WarningMsg
highlight default link dwlogInfo Identifier
highlight default link dwlogDebug Comment
highlight default link dwlogTimestamp Number
highlight default link dwlogLocation Underlined
highlight default link dwlogException Exception
let b:current_syntax = 'dwlog'
