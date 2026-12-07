/*задание 1: самолёты с дальностью 3000–7000 км*/
SELECT
    model ->> 'en' AS airplane_model,
    range,
    speed
FROM airplanes_data
WHERE range BETWEEN 3000 AND 7000
ORDER BY range DESC;

/*задание 2: airbus/boeing*/
SELECT
    model ->> 'en' AS airplane_model,
    range,
    speed
FROM airplanes_data
WHERE model ->> 'en' LIKE 'Airbus%'
   OR model ->> 'en' LIKE 'Boeing%';

/*задание 3: класс дальности*/
SELECT
    model ->> 'en' AS airplane_model,
    range,
    CASE
        WHEN range < 3000                THEN 'Ближнемагистральный'
        WHEN range BETWEEN 3000 AND 6000 THEN 'Среднемагистральный'
        ELSE 'Дальнемагистральный'
    END AS type
FROM airplanes_data;

/*задание 4: количество рейсов по статусам*/
SELECT
    status,
    COUNT(*) AS flights_count
FROM flights
GROUP BY status
ORDER BY flights_count DESC;

/*задание 5: маршруты с моделью самолёта*/
SELECT
    r.route_no,
    r.departure_airport,
    r.arrival_airport,
    r.airplane_code,
    a.model ->> 'en' AS airplane_model
FROM routes r
JOIN airplanes_data a ON r.airplane_code = a.airplane_code
ORDER BY r.route_no;

/*задание 6: количество мест по классам для каждой модели*/
SELECT
    a.model ->> 'en'      AS airplane_model,
    s.fare_conditions,
    COUNT(*)              AS seats_count
FROM seats s
JOIN airplanes_data a ON s.airplane_code = a.airplane_code
GROUP BY a.model ->> 'en', s.fare_conditions
ORDER BY airplane_model, s.fare_conditions;

/*задание 7: пассажиры без посадочного талона на вылетевший рейс*/
SELECT
    t.passenger_name,
    t.ticket_no,
    s.flight_id,
    f.actual_departure
FROM segments s
JOIN tickets t ON s.ticket_no = t.ticket_no
JOIN flights f ON s.flight_id = f.flight_id
LEFT JOIN boarding_passes bp
       ON s.ticket_no = bp.ticket_no
      AND s.flight_id = bp.flight_id
WHERE f.actual_departure IS NOT NULL
  AND bp.ticket_no IS NULL
ORDER BY f.actual_departure DESC;

/*задание 8: несовпадение оплаченного и фактического класса места*/
SELECT
    t.passenger_name,
    f.flight_id,
    a.model ->> 'en'    AS airplane_model,
    bp.seat_no,
    seg.fare_conditions AS paid_class,
    st.fare_conditions  AS actual_seat_class
FROM segments seg
JOIN tickets t ON seg.ticket_no = t.ticket_no
JOIN boarding_passes bp
     ON seg.ticket_no = bp.ticket_no
    AND seg.flight_id = bp.flight_id
JOIN flights f ON seg.flight_id = f.flight_id
JOIN routes r
     ON f.route_no = r.route_no
    AND r.validity @> f.scheduled_departure
JOIN airplanes_data a ON r.airplane_code = a.airplane_code
JOIN seats st
     ON r.airplane_code = st.airplane_code
    AND bp.seat_no = st.seat_no
WHERE seg.fare_conditions <> st.fare_conditions
ORDER BY t.passenger_name, f.flight_id;

/*задание 9: статистика по направлениям*/
SELECT
    r.departure_airport,
    r.arrival_airport,
    COUNT(*)               AS segments_count,
    MIN(s.price)           AS min_price,
    MAX(s.price)           AS max_price,
    ROUND(AVG(s.price), 2) AS avg_price,
    SUM(s.price)           AS total_revenue
FROM segments s
JOIN flights f ON s.flight_id = f.flight_id
JOIN routes r
     ON f.route_no = r.route_no
    AND r.validity @> f.scheduled_departure
GROUP BY r.departure_airport, r.arrival_airport
HAVING COUNT(*) > 100
ORDER BY total_revenue DESC;

/*задание 10: пассажиры с более чем одним классом обслуживания*/
SELECT
    t.passenger_id,
    t.passenger_name,
    COUNT(*)                          AS segments_count,
    COUNT(DISTINCT s.fare_conditions) AS classes_count
FROM segments s
JOIN tickets t ON s.ticket_no = t.ticket_no
GROUP BY t.passenger_id, t.passenger_name
HAVING COUNT(DISTINCT s.fare_conditions) > 1
ORDER BY classes_count DESC, segments_count DESC;