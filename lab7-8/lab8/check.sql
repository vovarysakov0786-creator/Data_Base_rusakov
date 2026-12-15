SELECT c.customer_id,c.bonus_balance,count(o.bonus_op_id) AS operations,
       coalesce(sum(o.bonus_amount),0) AS spent,
       c.bonus_balance+coalesce(sum(o.bonus_amount),0)=100 AS invariant_ok
FROM customer c LEFT JOIN bonus_operation o ON o.customer_id=c.customer_id AND o.op_type='redemption'
WHERE c.customer_id IN (1,2) GROUP BY c.customer_id ORDER BY c.customer_id;
