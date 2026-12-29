'use strict';
var server = require('server');
server.extend(module.superModule);
// server.get('Commented', handler);
/* server.get("Another", handler); */
var text = "server.get('String', handler)";
function privateHelper() {}
server.get(
	'Show',
	function view(req, res, next) {
		res.render('home/banner');
		next();
	}
);
server.post ( /* route */ "Send", handler);
server.use('List', handler);
server.append('Show', middleware);
server.prepend('Send', middleware);
server.replace('Index', middleware);
server.get('Dynamic' + name, handler);
module.exports = server.exports();
