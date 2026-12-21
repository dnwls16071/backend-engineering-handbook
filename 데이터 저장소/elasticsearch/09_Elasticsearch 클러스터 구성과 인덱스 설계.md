# Elasticsearch Cluster Topology and Index Design

노드 역할을 확인하고, 인덱스 경계·샤드 수·필드 매핑을 정할 때 어떤
질문을 해야 하는지 살펴본다. 실습은 기존 Elasticsearch 9.4.2 Docker 노드를 사용한다.

## 1. 노드 역할과 요청 조정

| 역할             | 담당하는 작업                                                                                    |
|------------------|--------------------------------------------------------------------------------------------------|
| 마스터 적격 노드 | 선거에 참여한다. 선출된 마스터는 인덱스 생성, 매핑 변경과 샤드 할당 등 클러스터 상태를 관리한다. |
| 데이터 노드      | 샤드를 저장하고 샤드 수준의 색인·검색·집계를 실행한다.                                           |
| 인제스트 노드    | 인제스트 파이프라인의 프로세서로 문서를 색인 전에 변환한다.                                      |
| 요청을 받은 노드 | 요청을 적절한 샤드로 보내고 결과를 모은다. 모든 노드가 이 조정 역할을 할 수 있다.                |

단일 노드에서는 한 노드가 여러 역할을 맡는다. `_nodes`의 역할 목록과 `_cat/master`에서 현재 선출된 마스터를 비교한다.

```http
GET /_nodes?filter_path=nodes.*.name,nodes.*.roles

GET /_cat/master?v=true&h=id,node

GET /_cat/shards/es-shard-lab?v=true&h=index,shard,prirep,state,node
```

![선출된 마스터의 클러스터 상태 관리와 조정 노드의 검색 실행 경로](image/09_elasticsearch_cluster_control_and_data_paths.png)

## 2. 인덱스 경계와 샤드 수

인덱스는 매핑과 수명 주기를 함께 관리할 문서를 묶는 단위다. 샤드는 그 인덱스의 데이터를 나누는 Lucene 인덱스다. 검색할 인덱스와 샤드가 많아지면 조정 노드가 더 많은 응답을 모아야 한다. 샤드가 커지면 장애
후 사본을 옮기거나 복구하는 시간이 늘 수 있다. 실제 문서 크기·검색 패턴·목표 복구 시간을 기준으로 샤드 수를 정한다.

일반 인덱스의 프라이머리 샤드 수는 생성 시 정하고, 이후 바꿔야 하면 새 인덱스로 재색인하거나 요건이 맞을 때 `split` 또는 `shrink`를 사용한다. 레플리카 수는 설정으로 조정할 수 있다. 사본을 분산할
데이터 노드가 충분한지도 함께 확인한다.

![같은 인덱스 크기에서 프라이머리 두 개면 검색은 두 샤드 그룹에, 네 개면 네 그룹에 분산된다. 각 그룹은 가능한 사본 중 하나에서 읽는다. 복구는 샤드 사본 단위로 진행되므로 샤드가 커지면 복구 시간이 늘 수 있다.](image/09_elasticsearch_shard_fanout_and_recovery_tradeoff.png)

## 3. 쿼리에서 매핑 역으로 설계하기

`es-catalog`에서 상품명은 `text`로 검색하고, 이름순 정렬에는 `title.raw`를
사용한다. 가격 범위에는 숫자 타입을, 출시일 필터에는 날짜 타입을 쓴다. 판매처와 가격이 같은 배열 요소에서 동시에 일치해야 하므로 `offers`를 `nested`로 지정했다.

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
GET /es-catalog/_mapping

GET /es-catalog/_settings?filter_path=*.settings.index.number_of_shards,*.settings.index.number_of_replicas
```

애플리케이션에는 물리 인덱스 이름 대신 별칭을 노출할 수 있다. 새 매핑이 필요하면 데이터 복사와 검증을 마친 뒤 별칭을 바꾼다.

![상품명 전문 검색은 title text, 이름순 정렬은 title.raw keyword를 사용한다. 가격 범위는 price integer, 날짜 범위는 releasedAt date, 판매처와 가격의 배열 요소 일치는 offers nested로 처리한다.](image/09_elasticsearch_query_requirements_to_mapping.png)

> **공식
>
> 문서** [Node roles](https://www.elastic.co/docs/deploy-manage/distributed-architecture/clusters-nodes-shards/node-roles) · [Node information API](https://www.elastic.co/docs/api/doc/elasticsearch/operation/operation-nodes-info) · [분산 읽기 경로](https://www.elastic.co/docs/deploy-manage/distributed-architecture/reading-and-writing-documents) · [샤드 크기와 개수](https://www.elastic.co/docs/deploy-manage/production-guidance/optimize-performance/size-shards) · [인덱스 설정](https://www.elastic.co/docs/reference/elasticsearch/index-settings/index-modules) · [읽기와 쓰기](https://www.elastic.co/docs/deploy-manage/distributed-architecture/reading-and-writing-documents) · [매핑](https://www.elastic.co/docs/manage-data/data-store/mapping) · [Aliases](https://www.elastic.co/docs/manage-data/data-store/aliases) · [Multi-fields](https://www.elastic.co/docs/reference/elasticsearch/mapping-reference/multi-fields) · [Nested 필드](https://www.elastic.co/docs/reference/elasticsearch/mapping-reference/nested)
