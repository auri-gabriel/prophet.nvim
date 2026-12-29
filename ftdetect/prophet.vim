if exists('did_load_filetypes')
  finish
endif
augroup prophet_filetypes
  autocmd!
  autocmd BufRead,BufNewFile *.isml setfiletype isml
  autocmd BufRead,BufNewFile *.ds setfiletype dwscript
augroup END
