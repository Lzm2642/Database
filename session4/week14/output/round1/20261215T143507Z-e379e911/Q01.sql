SELECT product_code, product_name, price
FROM product
WHERE status = '在售'
GROUP BY product_code, product_name, price
HAVING price >= 29
ORDER BY price DESC