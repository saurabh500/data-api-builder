import http from 'k6/http';
import { check } from 'k6';

const baseUrl = __ENV.BASE_URL || 'http://127.0.0.1:5000';
const duration = __ENV.DURATION || '30s';
const pointVus = Number(__ENV.POINT_VUS || 50);
const collectionVus = Number(__ENV.COLLECTION_VUS || 5);

export const options = {
  summaryTrendStats: ['avg', 'min', 'med', 'max', 'p(95)', 'p(99)'],
  scenarios: {
    point_reads: {
      executor: 'constant-vus',
      vus: pointVus,
      duration,
      exec: 'pointRead',
    },
    collection_reads: {
      executor: 'constant-vus',
      vus: collectionVus,
      duration,
      exec: 'collectionRead',
    },
  },
  thresholds: {
    http_req_failed: ['rate < 0.001'],
    'http_req_duration{kind:point}': ['p(99) < 1000'],
    'http_req_duration{kind:collection}': ['p(99) < 2000'],
  },
};

export function pointRead() {
  const id = 1 + (__ITER % 10000);
  const response = http.get(`${baseUrl}/api/Author/id/${id}`, {
    tags: { kind: 'point' },
  });
  check(response, {
    'point read is 200': (res) => res.status === 200,
    'point read has a value array': (res) => res.json('value')?.length === 1,
  });
}

export function collectionRead() {
  const response = http.get(`${baseUrl}/api/Author?$first=100`, {
    tags: { kind: 'collection' },
  });
  check(response, {
    'collection read is 200': (res) => res.status === 200,
    'collection has 100 values': (res) => res.json('value')?.length === 100,
  });
}
