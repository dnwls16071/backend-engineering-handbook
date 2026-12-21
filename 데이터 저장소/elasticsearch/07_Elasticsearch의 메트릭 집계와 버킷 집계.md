# Elasticsearch Metric and Bucket Aggregations

메트릭 집계는 문서의 값에서 평균, 합계, 최댓값 같은 수치를 만든다. 버킷 집계는 문서를 범주나 구간으로 묶는다. 버킷마다 메트릭을 계산하면 분류별 통계를 만들 수 있다.

## 1. 숫자 통계

`es-catalog`에서 액세서리만 골라 통계를 계산한다. `size:0`은 검색 히트를 반환하지 않도록 지정한다. 액세서리
상품 두 개의 평균 가격은 `57.5`이고 재고 합계는 `30`이다.

<details markdown="1">
<summary>빈 실습 클러스터에서 상품 매핑과 샘플 데이터 준비</summary>

```http
PUT /_index_template/es-catalog-lab
{
  "index_patterns":["es-catalog-v*"],
  "template":{
    "settings":{"number_of_shards":1,"number_of_replicas":0},
    "mappings":{
      "dynamic":"strict",
      "properties":{
        "productId":{"type":"keyword"},
        "title":{"type":"text","fields":{"raw":{"type":"keyword","ignore_above":256}}},
        "description":{"type":"text"},
        "category":{"type":"keyword"},
        "price":{"type":"integer"},
        "stock":{"type":"long"},
        "releasedAt":{"type":"date","format":"strict_date_optional_time||epoch_millis"},
        "sku":{"type":"keyword"},
        "offers":{
          "type":"nested",
          "properties":{"seller":{"type":"keyword"},"price":{"type":"integer"}}
        }
      }
    }
  }
}

PUT /es-catalog-v1
{"aliases":{"es-catalog":{"is_write_index":true}}}

POST /es-catalog/_bulk?refresh=wait_for
{"index":{"_id":"p1"}}
{"productId":"p1","title":"Compact mechanical keyboard","description":"Quiet keys and wired connectivity","category":"accessories","price":80,"stock":12,"releasedAt":"2026-01-03T09:00:00Z","sku":"key-100","offers":[{"seller":"store-a","price":80},{"seller":"store-b","price":70}]}
{"index":{"_id":"p2"}}
{"productId":"p2","title":"Wireless mouse","description":"Compact mouse with silent switches","category":"accessories","price":35,"stock":18,"releasedAt":"2026-02-10","sku":"mouse-200","offers":[{"seller":"store-a","price":35}]}
{"index":{"_id":"p3"}}
{"productId":"p3","title":"Monitor stand","description":"Aluminum stand for compact desks","category":"furniture","price":35,"stock":4,"releasedAt":"2026-03-05"}
```

</details>

```http
GET /es-catalog/_search
{
  "size":0,
  "query":{"term":{"category":"accessories"}},
  "aggs":{
    "average_price":{"avg":{"field":"price"}},
    "total_stock":{"sum":{"field":"stock"}},
    "price_stats":{"stats":{"field":"price"}}
  }
}
```

결과는 `aggregations.average_price.value` 등 집계 이름 아래에 들어간다. `stats`는 개수, 최솟값, 최댓값, 평균, 합계를 함께 반환한다. 값이 없는 문서는 기본적으로 해당 필드
집계에 기여하지 않는다.

![category=accessories로 p1과 p2를 선택한다. 가격 80과 35의 평균은 57.5이고, 재고 12와 18의 합계는 30이다. size:0은 히트 목록만 비우고 집계 결과는 반환한다.](image/07_elasticsearch_metric_aggregation_inputs_and_results.png)

## 2. 범주별 버킷과 하위 집계

`terms`로 상품 분류별 버킷을 만들고 각 버킷 안의 평균 가격을 구한다. 함께 요청하는 `date_histogram`은 상품 출시일을 달력 기준 월로 묶는다.

```http
GET /es-catalog/_search
{
  "size":0,
  "aggs":{
    "by_category":{
      "terms":{"field":"category","size":10},
      "aggs":{"average_price":{"avg":{"field":"price"}}}
    },
    "releases_by_month":{
      "date_histogram":{"field":"releasedAt","calendar_interval":"month","min_doc_count":1}
    }
  }
}
```

`buckets`의 `key`에는 범주 또는 기간, `doc_count`에는 문서 수가 들어간다. 여러 샤드에서 `terms`를 실행하면 샤드별 상위 후보만 모으기 때문에 일부 문서 수에 오차가 생길 수 있다.
`doc_count_error_upper_bound`와 `sum_other_doc_count`를 확인한다. 모든 고유한 버킷을 순회하려면 `composite`의 `after_key`를 사용한다.

![샤드별 terms 후보가 조정 노드에서 합쳐져 버킷과 하위 집계가 되는 과정](image/07_elasticsearch_bucket_metric_shard_reduction.png)

> **공식
>
> 문서** [Aggregations](https://www.elastic.co/docs/explore-analyze/query-filter/aggregations) · [Metric aggregations](https://www.elastic.co/docs/reference/aggregations/metrics) · [Terms aggregation](https://www.elastic.co/docs/reference/aggregations/search-aggregations-bucket-terms-aggregation) · [Date histogram aggregation](https://www.elastic.co/docs/reference/aggregations/search-aggregations-bucket-datehistogram-aggregation) · [Composite aggregation](https://www.elastic.co/docs/reference/aggregations/search-aggregations-bucket-composite-aggregation) · [메트릭 집계](https://www.elastic.co/docs/reference/aggregations/metrics)
