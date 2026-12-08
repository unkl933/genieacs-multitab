/**
 * GenieACS Integrated All-in-One API & Web Router
 * Native Koa Router for GenieACS UI - Replaces external Python agent & sidecar ports.
 */

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
let MongoClient, Router;
try {
  MongoClient = require('mongodb').MongoClient;
} catch (e) {
  MongoClient = require(path.resolve(__dirname, 'node_modules/mongodb')).MongoClient;
}
try {
  Router = require('koa-router');
} catch (e) {
  Router = require(path.resolve(__dirname, 'node_modules/koa-router'));
}

const PUBLIC_DIR = path.resolve(__dirname, 'public');

let dbClient = null;
let db = null;

const DEFAULT_MONGO_URIS = [
  process.env.GENIEACS_MONGODB_CONNECTION_URL
].filter(Boolean);

async function getDb() {
  if (db) return db;
  for (const uri of DEFAULT_MONGO_URIS) {
    try {
      dbClient = new MongoClient(uri, { serverSelectionTimeoutMS: 3000 });
      await dbClient.connect();
      db = dbClient.db();
      const safeUri = uri.replace(/:([^:@]+)@/, ':****@');
      console.log(`[Integrated API] Terhubung ke MongoDB (${safeUri}) secara native`);
      return db;