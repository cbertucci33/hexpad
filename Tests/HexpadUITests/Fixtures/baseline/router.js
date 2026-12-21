'use strict';

const routes = new Map();

function register(path, handler) {
  if (typeof handler !== 'function') {
    throw new TypeError('handler must be a function');
  }
  routes.set(path, handler);
}

function dispatch(path) {
  const handler = routes.get(path);
  return handler ? handler() : { status: 404, body: 'not found' };
}

module.exports = { register, dispatch };
