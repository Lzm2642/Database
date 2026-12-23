SELECT member.member_id, member.member_name
FROM member
LEFT JOIN orders ON member.member_id = orders.member_id AND orders.status IN ('已完成')
WHERE orders.member_id IS NULL