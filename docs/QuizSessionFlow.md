# QuizSessionFlow.md — Сессия квиза (FINAL)

## 0) Контекст (MVP)
- 1 уровень = 10 вопросов
- 20 секунд на вопрос
- Таймер истёк → `selectedIndex=null`, `timedOut=true`, `isCorrect=false`
- Fact + “Далее” + “Пожаловаться” показываются **только после ответа/таймаута**
- Settings/Достижения во время Quiz запрещены

## 1) QuizSession (минимум)
- `sessionId`
- `cityId`, `levelIndex`
- `questionCount=10`, `timePerQuestionSec=20`
- `questionIds[10]` (уникальные)
- `seed` (ms)
- `answerOrder`: `{questionId: [origIndex0..3]}` — фиксируется один раз на сессию
- `startedAt`, `state=active|finished`

## 2) Start Quiz (создание сессии)
Вход:
- `cityId`
- `levelIndex`
- `mode: normal | retry`
- `playerId`

Seed:
- `seed = DateTime.now().millisecondsSinceEpoch` (MVP)

Выбор вопросов:
1) `pool = questionsByCity[cityId]`
2) Если `mode == retry`: исключаем `retryBlockedQuestionIds = lastSession.questionIds`
3) Выбираем 10 без повторов
4) Fallback (если пул мал):
   - исключаем максимум возможного
   - гарантируем `minNewCount = 5` новых вопросов (если возможно)

Перемешивание ответов:
- Для каждого `questionId` строим `answerOrder` (перестановка 4 индексов) на основе `seed`
- UI показывает ответы в этом порядке
- Correct определяется флагом `correct=true` в исходных данных, а не позицией

## 3) Во время квиза: answersLog
На каждый вопрос пишем запись:
```json
{
  "questionId": "q_1",
  "selectedIndex": 2,
  "isCorrect": true,
  "timeSpentMs": 8400,
  "timedOut": false
}
```

Timeout:
- `selectedIndex=null`
- `timedOut=true`
- `isCorrect=false`
- UI: все ответы серые, без подсветки правильного/неправильного

## 4) Submit Quiz (итоги)
Минимальный payload:
```json
{
  "submitQuiz": {
    "sessionId": "qs_...",
    "playerId": "guestLocalId_or_serverUserId",
    "cityId": "city_1",
    "levelIndex": 3,
    "seed": 1730001234567,
    "questionIds": ["q_1", "..."],
    "answersLog": [ ... ],
    "correctCount": 7,
    "finishedAt": 1730001300000
  }
}
```

Идемпотентность:
- `sessionId` — ключ; повторный submit не даёт награды второй раз.

## 5) Retry (“Заново”) — жёстко
- новая сессия → новый `sessionId` и `seed`
- набор `questionIds` должен отличаться
- окно анти-повторов: блокировать все 10 вопросов последней попытки (если позволяет пул)
